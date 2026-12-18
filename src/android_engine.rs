use std::collections::HashMap;
use std::ffi::{c_char, c_void, CString};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Instant;

use chrono::{Datelike, Local, NaiveDate};
use glow::HasContext;
use jni::objects::{JClass, JObject, JString};
use jni::sys::{jboolean, jfloat, jint, jlong, jstring};
use jni::JNIEnv;
use serde::Serialize;

use crate::board_renderer::BoardRenderer;
use crate::codec::LevelBinaryArchive;
use crate::game_engine::{ArrowSkin, GameSession, TapOutcome};
use crate::level_gen::LevelGenerator;
use crate::model::{level_type_for, LevelData, LevelType, MAX_LIVES};
use crate::persistence::{LevelResult, ProgressState};
use crate::platform;

static LEVELS_BIN: &[u8] = include_bytes!("../assets/levels.bin");

#[link(name = "EGL")]
extern "C" {
    fn eglGetProcAddress(procname: *const c_char) -> *const c_void;
}

#[derive(Debug, Clone, Copy)]
struct TouchPoint {
    pos_px: (f32, f32),
    down_pos_px: (f32, f32),
    down_time: f64,
    moved: bool,
    preview_active: bool,
    down_arrow: Option<usize>,
}

#[derive(Debug, Clone, Copy)]
struct BoardLayout {
    vp_left_px: f32,
    vp_top_px: f32,
    vp_w_px: f32,
    vp_h_px: f32,
    origin_x_px: f32,
    origin_y_px: f32,
    cell_px: f32,
    min_c: f32,
    max_c: f32,
    min_r: f32,
    max_r: f32,
}

#[derive(Serialize)]
struct CompleteInfo {
    level_number: u64,
    level_type: &'static str,
    stars: u8,
    reward: u32,
    max_streak: u32,
    moves_used: u32,
    is_daily: bool,
    is_sandbox: bool,
}

#[derive(Serialize)]
struct SessionSnapshot {
    level_number: u64,
    level_type: &'static str,
    is_daily: bool,
    is_sandbox: bool,
    grid_size: u8,
    total_arrows: usize,
    remaining_arrows: usize,
    clear_fraction: f32,
    streak: u32,
    wrong_flash: bool,
    gameplay_lives: i32,
    max_gameplay_lives: i32,
    moves_used: u32,
    max_tap_streak: u32,
    time_remaining_sec: i32,
    total_time_sec: i32,
    zoom: f32,
    preview_active: bool,
    preview_blocked: bool,
    deadlocked: bool,
    game_over: bool,
    game_over_timeout: bool,
    complete: Option<CompleteInfo>,
}

#[derive(Serialize)]
struct CalendarMeta {
    month_label: String,
    year: i32,
    month: u32,
    today_day: u32,
    days_in_month: u32,
    first_weekday_mon0: u32, // 0=Mon .. 6=Sun
    today_key: String,
    completed_days: Vec<u32>,
}

#[derive(Serialize)]
struct EngineSnapshot {
    current_level: u64,
    highest_unlocked_level: u64,
    coins: u32,
    hints: u32,
    lives: i32,
    max_lives: i32,
    heart_regen_secs: i64,
    total_score: u32,
    equipped_skin: String,
    arrow_speed_index: u8,
    sound_enabled: bool,
    music_enabled: bool,
    vibration_enabled: bool,
    time_limit_enabled: bool,
    show_fps: bool,
    demo_mode: bool,
    dev_unlocked: bool,
    has_unclaimed_daily_coin: bool,
    streak_days: u32,
    streak_cycle_day: usize,
    streak_reward_coins: u32,
    streak_reward_hints: u32,
    streak_reward_hearts: u32,
    has_unclaimed_streak_reward: bool,
    daily_challenge_streak: u32,
    daily_done_today: bool,
    calendar: CalendarMeta,
    level_stars: Vec<u8>, // 500 entries (level 1..=500)
    fps: u32,
    frame_ms: f32,
    worst_frame_ms: f32,
    toast_id: u64,
    toast_msg: Option<String>,
    need_heart_dialog_seq: u64,
    session: Option<SessionSnapshot>,
}

struct EngineState {
    progress: ProgressState,
    generator: LevelGenerator,
    archive: Option<LevelBinaryArchive<'static>>,
    session: Option<GameSession>,
    mask_bounds: (f32, f32, f32, f32),
    renderer: Option<BoardRenderer>,
    gl: Option<Arc<glow::Context>>,

    width_px: u32,
    height_px: u32,
    density: f32,
    board_visible: bool,
    paused: bool,
    board_top_px: f32,
    board_bottom_px: f32,

    camera_zoom: f32,
    camera_pan_px: (f32, f32),
    auto_zoom_target: Option<f32>,
    camera_focus_target: Option<(f32, f32, f32)>,
    pinch_started: bool,
    pinch_anchor_dist: f32,
    active_touches: HashMap<u64, TouchPoint>,
    last_layout: Option<BoardLayout>,

    is_daily: bool,
    daily_date_key: Option<String>,
    is_sandbox: bool,
    sandbox_grid_size: u8,
    total_time: f32,
    time_remaining: f32,
    last_sec_emitted: i32,
    last_heart_sec: i64,

    complete_info: Option<CompleteInfo>,
    game_over: bool,
    game_over_timeout: bool,
    show_deadlock: bool,
    inspecting_deadlock: bool,
    dev_unlocked: bool,

    toast_id: u64,
    toast_msg: Option<String>,
    need_heart_dialog_seq: u64,

    start_instant: Instant,
    last_frame_instant: Instant,
    fps_accum: f32,
    fps_frames: u32,
    current_fps: f32,
    frame_ms: f32,
    worst_frame_ms: f32,
    worst_accum: f32,
    ui_dirty: bool,
}

static ENGINE: OnceLock<Mutex<EngineState>> = OnceLock::new();

impl EngineState {
    fn new(data_dir: String, density: f32) -> Self {
        let progress = ProgressState::load_or_create(data_dir.into());
        platform::set_music_enabled(progress.music_enabled);
        let now = Instant::now();
        let archive = LevelBinaryArchive::from_bytes(LEVELS_BIN).ok();
        Self {
            progress,
            generator: LevelGenerator::new(),
            archive,
            session: None,
            mask_bounds: (0.0, 9.0, 0.0, 9.0),
            renderer: None,
            gl: None,
            width_px: 1080,
            height_px: 1920,
            density: density.max(1.0),
            board_visible: false,
            paused: false,
            board_top_px: 160.0,
            board_bottom_px: 80.0,
            camera_zoom: 1.0,
            camera_pan_px: (0.0, 0.0),
            auto_zoom_target: None,
            camera_focus_target: None,
            pinch_started: false,
            pinch_anchor_dist: 0.0,
            active_touches: HashMap::new(),
            last_layout: None,
            is_daily: false,
            daily_date_key: None,
            is_sandbox: false,
            sandbox_grid_size: 20,
            total_time: 0.0,
            time_remaining: 0.0,
            last_sec_emitted: -1,
            last_heart_sec: -1,
            complete_info: None,
            game_over: false,
            game_over_timeout: false,
            show_deadlock: false,
            inspecting_deadlock: false,
            dev_unlocked: false,
            toast_id: 0,
            toast_msg: None,
            need_heart_dialog_seq: 0,
            start_instant: now,
            last_frame_instant: now,
            fps_accum: 0.0,
            fps_frames: 0,
            current_fps: 60.0,
            frame_ms: 16.6,
            worst_frame_ms: 16.6,
            worst_accum: 0.0,
            ui_dirty: true,
        }
    }

    fn push_toast(&mut self, msg: impl Into<String>) {
        self.toast_id += 1;
        self.toast_msg = Some(msg.into());
        self.ui_dirty = true;
    }

    fn start_level_internal(&mut self, level_number: u64, sandbox_grid: Option<u8>, daily: Option<(String, u64)>) -> bool {
        self.progress.refresh_hearts();
        if self.progress.effective_lives() <= 0 {
            self.need_heart_dialog_seq += 1;
            self.ui_dirty = true;
            return false;
        }

        let level: LevelData = if let Some((ref key, seed)) = daily {
            self.is_daily = true;
            self.daily_date_key = Some(key.clone());
            self.is_sandbox = false;
            self.generator.generate_daily_challenge(seed)
        } else if let Some(gs) = sandbox_grid {
            self.is_daily = false;
            self.daily_date_key = None;
            self.is_sandbox = true;
            self.sandbox_grid_size = gs;
            self.generator.generate_level(level_number, Some(gs), None, false)
        } else {
            self.is_daily = false;
            self.daily_date_key = None;
            self.is_sandbox = false;
            self.archive
                .as_ref()
                .and_then(|arch| arch.decode_level_by_number(level_number))
                .unwrap_or_else(|| self.generator.generate_level(level_number, None, None, false))
        };

        let grid_size = level.grid_size;
        let arrow_count = level.arrows.len();
        let n = grid_size as usize;
        let (mut min_r, mut max_r, mut min_c, mut max_c) = (n as f32, 0.0f32, n as f32, 0.0f32);
        for r in 0..n {
            for c in 0..n {
                if level.mask[r * n + c] {
                    min_r = min_r.min(r as f32);
                    max_r = max_r.max(r as f32);
                    min_c = min_c.min(c as f32);
                    max_c = max_c.max(c as f32);
                }
            }
        }
        if min_r > max_r {
            min_r = 0.0;
            max_r = (n.saturating_sub(1)) as f32;
            min_c = 0.0;
            max_c = (n.saturating_sub(1)) as f32;
        }
        self.mask_bounds = (min_c, max_c, min_r, max_r);

        let skin = ArrowSkin::from_str(&self.progress.equipped_skin);
        let speed = self.progress.arrow_speed_index;
        let session = GameSession::new(level, skin, speed);

        self.session = Some(session);
        self.camera_zoom = 1.0;
        self.camera_pan_px = (0.0, 0.0);
        self.camera_focus_target = None;
        self.pinch_started = false;
        self.active_touches.clear();
        self.complete_info = None;
        self.game_over = false;
        self.game_over_timeout = false;
        self.show_deadlock = false;
        self.inspecting_deadlock = false;
        self.paused = false;

        if self.progress.time_limit_enabled && level_number > 15 {
            let secs = (90.0 + arrow_count as f32 * 2.2).clamp(90.0, 360.0);
            self.total_time = secs;
            self.time_remaining = secs;
        } else {
            self.total_time = 0.0;
            self.time_remaining = 0.0;
        }
        self.last_sec_emitted = self.time_remaining.ceil() as i32;

        if grid_size >= 22 || arrow_count >= 70 {
            self.auto_zoom_target = Some(1.30);
        } else {
            self.auto_zoom_target = None;
        }

        // Note: static VBO upload is performed on the GL thread inside `draw_frame()`
        // where the EGL context is current (`session.static_dirty == true`).
        self.ui_dirty = true;
        true
    }

    fn compute_board_layout(&self) -> Option<BoardLayout> {
        let _sess = self.session.as_ref()?;
        let w = self.width_px.max(1) as f32;
        let h = self.height_px.max(1) as f32;
        let top = self.board_top_px.clamp(0.0, h * 0.6);
        let bottom = self.board_bottom_px.clamp(0.0, h * 0.4);
        let vp_h = (h - top - bottom).max(120.0);
        let vp_w = w;

        let (min_c, max_c, min_r, max_r) = self.mask_bounds;
        let active_cols = (max_c - min_c + 1.0).max(1.0);
        let active_rows = (max_r - min_r + 1.0).max(1.0);
        let pad = 18.0 * self.density;
        let base_cell = ((vp_w - pad * 2.0) / active_cols)
            .min((vp_h - pad * 2.0) / active_rows)
            .max(4.0);
        let cell_px = base_cell * self.camera_zoom;
        let center_x = vp_w * 0.5;
        let center_y = top + vp_h * 0.5;
        let origin_x_px = center_x - ((min_c + max_c + 1.0) * 0.5) * cell_px + self.camera_pan_px.0;
        let origin_y_px = center_y - ((min_r + max_r + 1.0) * 0.5) * cell_px + self.camera_pan_px.1;

        Some(BoardLayout {
            vp_left_px: 0.0,
            vp_top_px: top,
            vp_w_px: vp_w,
            vp_h_px: vp_h,
            origin_x_px,
            origin_y_px,
            cell_px,
            min_c,
            max_c,
            min_r,
            max_r,
        })
    }

    fn clamp_pan(&mut self, layout: &BoardLayout) {
        let half_w = ((layout.max_c - layout.min_c + 1.0) * layout.cell_px * 0.5).max(80.0 * self.density);
        let half_h = ((layout.max_r - layout.min_r + 1.0) * layout.cell_px * 0.5).max(80.0 * self.density);
        self.camera_pan_px.0 = self.camera_pan_px.0.clamp(-half_w, half_w);
        self.camera_pan_px.1 = self.camera_pan_px.1.clamp(-half_h, half_h);
    }

    fn handle_touch(&mut self, action: i32, pointer_id: u64, x_px: f32, y_px: f32) {
        if !self.board_visible || self.paused || self.complete_info.is_some() || self.game_over || self.show_deadlock {
            self.active_touches.clear();
            return;
        }
        let Some(layout) = self.compute_board_layout() else {
            return;
        };
        let now = self.start_instant.elapsed().as_secs_f64();

        match action {
            0 => {
                if y_px < layout.vp_top_px || y_px > layout.vp_top_px + layout.vp_h_px {
                    return;
                }
                self.auto_zoom_target = None;
                self.camera_focus_target = None;
                let down_arrow = if self.active_touches.is_empty() {
                    let gx = (x_px - layout.origin_x_px) / layout.cell_px;
                    let gy = (y_px - layout.origin_y_px) / layout.cell_px;
                    self.session.as_ref().and_then(|s| s.resolve_arrow_at(gx, gy))
                } else {
                    if let Some(ref mut s) = self.session {
                        if s.preview_arrow.is_some() {
                            s.clear_preview();
                            self.ui_dirty = true;
                        }
                    }
                    for tp in self.active_touches.values_mut() {
                        tp.moved = true;
                    }
                    None
                };

                self.active_touches.insert(
                    pointer_id,
                    TouchPoint {
                        pos_px: (x_px, y_px),
                        down_pos_px: (x_px, y_px),
                        down_time: now,
                        moved: !self.active_touches.is_empty(),
                        preview_active: false,
                        down_arrow,
                    },
                );
                if self.active_touches.len() == 2 {
                    let vals: Vec<_> = self.active_touches.values().map(|t| t.pos_px).collect();
                    self.pinch_started = false;
                    self.pinch_anchor_dist = (vals[0].0 - vals[1].0).hypot(vals[0].1 - vals[1].1).max(1.0);
                }
            }
            1 => {
                if self.active_touches.len() >= 2 {
                    let mut keys: Vec<u64> = self.active_touches.keys().copied().collect();
                    keys.sort_unstable();
                    let (k0, k1) = (keys[0], keys[1]);
                    if pointer_id != k0 && pointer_id != k1 {
                        if let Some(tp) = self.active_touches.get_mut(&pointer_id) {
                            tp.pos_px = (x_px, y_px);
                        }
                        return;
                    }
                    let p0_old = self.active_touches[&k0].pos_px;
                    let p1_old = self.active_touches[&k1].pos_px;
                    let old_mid = ((p0_old.0 + p1_old.0) * 0.5, (p0_old.1 + p1_old.1) * 0.5);
                    let old_dist = ((p0_old.0 - p1_old.0).hypot(p0_old.1 - p1_old.1)).max(1.0);

                    if let Some(tp) = self.active_touches.get_mut(&pointer_id) {
                        tp.pos_px = (x_px, y_px);
                        tp.moved = true;
                    }

                    let p0_new = self.active_touches[&k0].pos_px;
                    let p1_new = self.active_touches[&k1].pos_px;
                    let new_mid = ((p0_new.0 + p1_new.0) * 0.5, (p0_new.1 + p1_new.1) * 0.5);
                    let new_dist = ((p0_new.0 - p1_new.0).hypot(p0_new.1 - p1_new.1)).max(1.0);

                    if !self.pinch_started {
                        if (new_dist - self.pinch_anchor_dist).abs() > 14.0 * self.density {
                            self.pinch_started = true;
                        } else {
                            return;
                        }
                    }

                    let scale = (new_dist / old_dist).clamp(0.85, 1.18);
                    let old_zoom = self.camera_zoom;
                    let new_zoom = (old_zoom * scale).clamp(0.75, 4.0);
                    let factor = new_zoom / old_zoom;

                    let cx = layout.vp_left_px + layout.vp_w_px * 0.5;
                    let cy = layout.vp_top_px + layout.vp_h_px * 0.5;
                    let rel_x = old_mid.0 - cx;
                    let rel_y = old_mid.1 - cy;
                    self.camera_pan_px.0 = (self.camera_pan_px.0 - rel_x) * factor + rel_x + (new_mid.0 - old_mid.0);
                    self.camera_pan_px.1 = (self.camera_pan_px.1 - rel_y) * factor + rel_y + (new_mid.1 - old_mid.1);
                    self.camera_zoom = new_zoom;
                    self.clamp_pan(&layout);
                    self.ui_dirty = true;
                } else if let Some(tp) = self.active_touches.get_mut(&pointer_id) {
                    let dx = x_px - tp.pos_px.0;
                    let dy = y_px - tp.pos_px.1;
                    tp.pos_px = (x_px, y_px);
                    let dist_down = (x_px - tp.down_pos_px.0).hypot(y_px - tp.down_pos_px.1);
                    if !tp.moved && dist_down > 10.0 * self.density {
                        tp.moved = true;
                        tp.preview_active = false;
                        if let Some(ref mut s) = self.session {
                            if s.preview_arrow.is_some() {
                                s.clear_preview();
                                self.ui_dirty = true;
                            }
                        }
                    }
                    if tp.moved {
                        self.camera_pan_px.0 += dx;
                        self.camera_pan_px.1 += dy;
                        self.clamp_pan(&layout);
                    }
                }
            }
            2 => {
                let removed = self.active_touches.remove(&pointer_id);
                if let Some(ref mut s) = self.session {
                    if s.preview_arrow.is_some() {
                        s.clear_preview();
                        self.ui_dirty = true;
                    }
                }
                if let Some(tp) = removed {
                    if !tp.moved && !tp.preview_active && self.active_touches.is_empty() {
                        let target = tp.down_arrow.or_else(|| {
                            let gx = (x_px - layout.origin_x_px) / layout.cell_px;
                            let gy = (y_px - layout.origin_y_px) / layout.cell_px;
                            self.session.as_ref().and_then(|s| s.resolve_arrow_at(gx, gy))
                        });
                        if let Some(idx) = target {
                            self.execute_arrow_tap(idx, &layout);
                        }
                    }
                }
            }
            _ => {
                self.active_touches.remove(&pointer_id);
                if let Some(ref mut s) = self.session {
                    if s.preview_arrow.is_some() {
                        s.clear_preview();
                        self.ui_dirty = true;
                    }
                }
            }
        }
    }

    fn execute_arrow_tap(&mut self, arrow_idx: usize, layout: &BoardLayout) {
        let margin_cells = ((layout.vp_w_px.max(layout.vp_h_px)) / layout.cell_px.max(1.0)) * 0.6;
        let Some(ref mut sess) = self.session else { return };
        let (outcome, events) = sess.tap_arrow(arrow_idx, margin_cells);

        match outcome {
            TapOutcome::Exited => {
                if self.progress.sound_enabled {
                    platform::play_exit();
                }
                if self.progress.vibration_enabled {
                    platform::vibrate_light();
                }
                self.ui_dirty = true;
            }
            TapOutcome::Blocked => {
                if self.progress.sound_enabled {
                    if events.game_over {
                        platform::play_lose();
                    } else {
                        platform::play_wrong();
                    }
                }
                if self.progress.vibration_enabled {
                    platform::vibrate_medium();
                }
                if !events.game_over {
                    if let Some((hx, hy)) = events.collision_focus {
                        let target_z = self.camera_zoom.max(1.90).min(2.60);
                        self.auto_zoom_target = None;
                        self.camera_focus_target = Some((target_z, hx, hy));
                    }
                } else {
                    self.progress.consume_heart();
                    self.game_over = true;
                    self.game_over_timeout = false;
                }
                self.ui_dirty = true;
            }
            TapOutcome::Ignored => {}
        }
    }

    fn on_level_completed(&mut self, level_number: u64, lives_lost: u32, total_arrows: usize, moves_used: u32, max_streak: u32) {
        if self.progress.sound_enabled {
            platform::play_win();
        }
        if self.progress.vibration_enabled {
            platform::vibrate_light();
        }
        let stars = ProgressState::calculate_stars(lives_lost, total_arrows, moves_used);
        let reward = if self.is_daily {
            if let Some(ref key) = self.daily_date_key {
                let first = !self.progress.daily_challenge_results.contains_key(key);
                let prev = self.progress.daily_challenge_results.get(key).copied().unwrap_or(0);
                if stars >= prev {
                    self.progress.daily_challenge_results.insert(key.clone(), stars);
                }
                let r = if !first { 0 } else if key == &ProgressState::today_key() { 25 } else { 10 };
                self.progress.coins += r;
                self.progress.save();
                r
            } else {
                0
            }
        } else if !self.is_sandbox {
            let first = !self.progress.level_results.contains_key(&level_number);
            let r = ProgressState::compute_coin_reward(level_number, stars, first);
            self.progress.coins += r;
            self.progress.record_level_complete(LevelResult {
                level_number,
                stars,
                score: 100 + (self.progress.effective_lives().max(0) as u32 * 50),
                moves_used,
                lives_lost,
                max_tap_streak: max_streak,
            });
            r
        } else {
            0
        };

        let ltype = if self.is_daily {
            "daily"
        } else if self.is_sandbox {
            "sandbox"
        } else {
            match level_type_for(level_number) {
                LevelType::Tutorial => "tutorial",
                LevelType::Normal => "normal",
                LevelType::Boss => "boss",
                LevelType::God => "god",
            }
        };

        self.complete_info = Some(CompleteInfo {
            level_number,
            level_type: ltype,
            stars,
            reward,
            max_streak,
            moves_used,
            is_daily: self.is_daily,
            is_sandbox: self.is_sandbox,
        });
        self.ui_dirty = true;
    }

    fn draw_frame(&mut self) -> bool {
        let now = Instant::now();
        let raw_dt = (now - self.last_frame_instant).as_secs_f32().max(0.0);
        self.last_frame_instant = now;

        // FPS telemetry
        self.fps_accum += raw_dt;
        self.fps_frames += 1;
        let cur_ms = raw_dt * 1000.0;
        if cur_ms > self.worst_accum {
            self.worst_accum = cur_ms;
        }
        if self.fps_accum >= 0.5 {
            self.current_fps = (self.fps_frames as f32 / self.fps_accum).round();
            self.frame_ms = (self.fps_accum / self.fps_frames as f32) * 1000.0;
            self.worst_frame_ms = self.worst_accum;
            self.fps_accum = 0.0;
            self.fps_frames = 0;
            self.worst_accum = 0.0;
            if self.progress.show_fps {
                self.ui_dirty = true;
            }
        }

        // Refresh heart regen timer countdown when below MAX_LIVES
        if let Some(secs) = self.progress.secs_until_next_heart() {
            if secs != self.last_heart_sec {
                self.last_heart_sec = secs;
                self.progress.refresh_hearts();
                self.ui_dirty = true;
            }
        } else if self.last_heart_sec != -1 {
            self.last_heart_sec = -1;
            self.progress.refresh_hearts();
            self.ui_dirty = true;
        }

        if self.board_visible {
            let elapsed_sec = self.start_instant.elapsed().as_secs_f64();
            if self.active_touches.len() == 1 && !self.paused && self.complete_info.is_none() && !self.game_over {
                if let Some(tp) = self.active_touches.values_mut().next() {
                    if !tp.moved && !tp.preview_active && (elapsed_sec - tp.down_time) >= 0.28 {
                        tp.preview_active = true;
                        if let Some(idx) = tp.down_arrow {
                            if let Some(ref mut s) = self.session {
                                s.start_preview(idx);
                                self.ui_dirty = true;
                            }
                        }
                    }
                }
            }

            if let Some((target_z, fx, fy)) = self.camera_focus_target {
                if let Some(lay) = self.compute_board_layout() {
                    let base_cell = lay.cell_px / self.camera_zoom.max(0.1);
                    let target_cell = base_cell * target_z;
                    let half_w = ((lay.max_c - lay.min_c + 1.0) * target_cell * 0.5).max(80.0 * self.density);
                    let half_h = ((lay.max_r - lay.min_r + 1.0) * target_cell * 0.5).max(80.0 * self.density);
                    let desired_px = (((lay.min_c + lay.max_c + 1.0) * 0.5 - fx) * target_cell).clamp(-half_w, half_w);
                    let desired_py = (((lay.min_r + lay.max_r + 1.0) * 0.5 - fy) * target_cell).clamp(-half_h, half_h);
                    let dz = target_z - self.camera_zoom;
                    let dx = desired_px - self.camera_pan_px.0;
                    let dy = desired_py - self.camera_pan_px.1;
                    let t = (raw_dt * 6.5).min(1.0);
                    self.camera_zoom += dz * t;
                    self.camera_pan_px.0 += dx * t;
                    self.camera_pan_px.1 += dy * t;
                    if dz.abs() < 0.005 && dx.hypot(dy) < 0.8 {
                        self.camera_zoom = target_z;
                        self.camera_pan_px = (desired_px, desired_py);
                        self.camera_focus_target = None;
                    }
                    self.ui_dirty = true;
                }
            } else if let Some(target_z) = self.auto_zoom_target {
                let diff = target_z - self.camera_zoom;
                if diff.abs() < 0.005 {
                    self.camera_zoom = target_z;
                    self.auto_zoom_target = None;
                } else {
                    self.camera_zoom += diff * (raw_dt * 4.0).min(1.0);
                }
                self.ui_dirty = true;
            }

            if self.total_time > 0.0
                && !self.paused
                && !self.inspecting_deadlock
                && self.complete_info.is_none()
                && !self.game_over
                && !self.show_deadlock
            {
                self.time_remaining = (self.time_remaining - raw_dt).max(0.0);
                let sec_int = self.time_remaining.ceil() as i32;
                if sec_int != self.last_sec_emitted {
                    self.last_sec_emitted = sec_int;
                    self.ui_dirty = true;
                }
                if self.time_remaining <= 0.0 {
                    if self.progress.sound_enabled {
                        platform::play_lose();
                    }
                    self.progress.consume_heart();
                    self.game_over = true;
                    self.game_over_timeout = true;
                    self.ui_dirty = true;
                }
            }

            let mut completed_info = None;
            let mut deadlocked_flag = false;
            if let Some(ref mut sess) = self.session {
                let events = sess.tick(raw_dt);
                if events.completed {
                    completed_info = Some((
                        sess.level.level_number,
                        sess.lives_lost,
                        sess.level.arrows.len(),
                        sess.moves_used,
                        sess.max_tap_streak,
                    ));
                }
                if events.deadlocked {
                    deadlocked_flag = true;
                }
            }

            if let Some((lvl, ll, tot, mv, ms)) = completed_info {
                self.on_level_completed(lvl, ll, tot, mv, ms);
            }
            if deadlocked_flag && !self.show_deadlock && !self.inspecting_deadlock {
                self.show_deadlock = true;
                self.ui_dirty = true;
            }
        }

        // OpenGL draw
        let layout = self.compute_board_layout();
        self.last_layout = layout;
        if let Some(ref gl) = self.gl {
            let gl = Arc::clone(gl);
            unsafe {
                gl.viewport(0, 0, self.width_px as i32, self.height_px as i32);
                gl.disable(glow::SCISSOR_TEST);
                gl.clear_color(0x17 as f32 / 255.0, 0x0C as f32 / 255.0, 0x2E as f32 / 255.0, 1.0);
                gl.clear(glow::COLOR_BUFFER_BIT);

                if self.board_visible {
                    if self.renderer.is_none() {
                        match BoardRenderer::new(&gl) {
                            Ok(br) => self.renderer = Some(br),
                            Err(e) => log::error!("BoardRenderer init failed: {}", e),
                        }
                    }
                    let time_sec = self.start_instant.elapsed().as_secs_f32();
                    if let (Some(ref mut br), Some(ref mut sess), Some(lay)) =
                        (&mut self.renderer, &mut self.session, layout)
                    {
                        br.prepare(&gl, sess, time_sec);
                        gl.enable(glow::SCISSOR_TEST);
                        let gl_y = (self.height_px as f32 - (lay.vp_top_px + lay.vp_h_px)).max(0.0) as i32;
                        gl.scissor(0, gl_y, self.width_px as i32, lay.vp_h_px.max(1.0) as i32);
                        br.draw(
                            &gl,
                            lay.origin_x_px,
                            lay.origin_y_px,
                            lay.cell_px,
                            self.width_px as f32,
                            self.height_px as f32,
                        );
                        gl.disable(glow::SCISSOR_TEST);
                    }
                }
            }
        }

        let dirty = self.ui_dirty;
        self.ui_dirty = false;
        dirty
    }

    fn build_snapshot(&mut self) -> EngineSnapshot {
        self.progress.refresh_hearts();
        self.progress.ensure_daily_month();

        let now_date = Local::now().date_naive();
        let year = now_date.year();
        let month = now_date.month();
        let first_of_month = NaiveDate::from_ymd_opt(year, month, 1).unwrap_or(now_date);
        let next_month = if month == 12 {
            NaiveDate::from_ymd_opt(year + 1, 1, 1)
        } else {
            NaiveDate::from_ymd_opt(year, month + 1, 1)
        }
        .unwrap_or(now_date);
        let days_in_month = (next_month - first_of_month).num_days().max(28) as u32;
        let first_wd = first_of_month.weekday().num_days_from_monday();

        const MONTH_NAMES: [&str; 12] = [
            "January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December",
        ];
        let prefix = format!("{:04}-{:02}-", year, month);
        let mut completed_days = Vec::new();
        for d in 1..=days_in_month {
            let k = format!("{}{:02}", prefix, d);
            if self.progress.daily_challenge_results.contains_key(&k) {
                completed_days.push(d);
            }
        }
        let today_key = ProgressState::today_key();
        let daily_done_today = self.progress.daily_challenge_results.contains_key(&today_key);

        let mut level_stars = Vec::with_capacity(500);
        for lvl in 1..=500u64 {
            level_stars.push(self.progress.get_stars(lvl));
        }

        let r = self.progress.current_streak_reward();
        let session_snap = self.session.as_ref().map(|sess| {
            let ltype = if self.is_daily {
                "daily"
            } else if self.is_sandbox {
                "sandbox"
            } else {
                match level_type_for(sess.level.level_number) {
                    LevelType::Tutorial => "tutorial",
                    LevelType::Normal => "normal",
                    LevelType::Boss => "boss",
                    LevelType::God => "god",
                }
            };
            let complete = self.complete_info.as_ref().map(|c| CompleteInfo {
                level_number: c.level_number,
                level_type: c.level_type,
                stars: c.stars,
                reward: c.reward,
                max_streak: c.max_streak,
                moves_used: c.moves_used,
                is_daily: c.is_daily,
                is_sandbox: c.is_sandbox,
            });
            SessionSnapshot {
                level_number: sess.level.level_number,
                level_type: ltype,
                is_daily: self.is_daily,
                is_sandbox: self.is_sandbox,
                grid_size: sess.level.grid_size,
                total_arrows: sess.level.arrows.len(),
                remaining_arrows: sess.remaining_arrows(),
                clear_fraction: sess.clear_fraction(),
                streak: sess.visible_streak(),
                wrong_flash: sess.wrong_flash_timer > 0.0,
                gameplay_lives: sess.lives,
                max_gameplay_lives: 3,
                moves_used: sess.moves_used,
                max_tap_streak: sess.max_tap_streak,
                time_remaining_sec: self.time_remaining.ceil().max(0.0) as i32,
                total_time_sec: self.total_time.ceil().max(0.0) as i32,
                zoom: self.camera_zoom,
                preview_active: sess.preview_arrow.is_some(),
                preview_blocked: sess.preview_arrow.as_ref().map(|(_, _, b)| *b).unwrap_or(false),
                deadlocked: self.show_deadlock,
                game_over: self.game_over,
                game_over_timeout: self.game_over_timeout,
                complete,
            }
        });

        EngineSnapshot {
            current_level: self.progress.current_level,
            highest_unlocked_level: self.progress.highest_unlocked_level,
            coins: self.progress.coins,
            hints: self.progress.hints,
            lives: self.progress.effective_lives(),
            max_lives: MAX_LIVES,
            heart_regen_secs: self.progress.secs_until_next_heart().unwrap_or(0),
            total_score: self.progress.total_score,
            equipped_skin: self.progress.equipped_skin.clone(),
            arrow_speed_index: self.progress.arrow_speed_index,
            sound_enabled: self.progress.sound_enabled,
            music_enabled: self.progress.music_enabled,
            vibration_enabled: self.progress.vibration_enabled,
            time_limit_enabled: self.progress.time_limit_enabled,
            show_fps: self.progress.show_fps,
            demo_mode: self.progress.demo_mode,
            dev_unlocked: self.dev_unlocked,
            has_unclaimed_daily_coin: self.progress.has_unclaimed_daily_coin(),
            streak_days: self.progress.streak_days,
            streak_cycle_day: self.progress.current_streak_day_in_cycle(),
            streak_reward_coins: r[0],
            streak_reward_hints: r[1],
            streak_reward_hearts: r[2],
            has_unclaimed_streak_reward: self.progress.has_unclaimed_streak_reward(),
            daily_challenge_streak: self.progress.daily_challenge_streak(),
            daily_done_today,
            calendar: CalendarMeta {
                month_label: MONTH_NAMES[(month as usize - 1).min(11)].to_string(),
                year,
                month,
                today_day: now_date.day(),
                days_in_month,
                first_weekday_mon0: first_wd,
                today_key,
                completed_days,
            },
            level_stars,
            fps: self.current_fps.round() as u32,
            frame_ms: self.frame_ms,
            worst_frame_ms: self.worst_frame_ms,
            toast_id: self.toast_id,
            toast_msg: self.toast_msg.clone(),
            need_heart_dialog_seq: self.need_heart_dialog_seq,
            session: session_snap,
        }
    }
}

fn with_engine<R>(f: impl FnOnce(&mut EngineState) -> R) -> Option<R> {
    let lock = ENGINE.get()?;
    let mut guard = lock.lock().ok()?;
    Some(f(&mut guard))
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeInit(
    mut env: JNIEnv,
    _cls: JClass,
    activity: JObject,
    data_dir: JString,
    density: jfloat,
) {
    android_logger::init_once(
        android_logger::Config::default()
            .with_max_level(log::LevelFilter::Info)
            .with_tag("ArrowEscapeRust"),
    );
    std::panic::set_hook(Box::new(|info| {
        log::error!("RUST PANIC: {}", info);
    }));

    let dir_str: String = env
        .get_string(&data_dir)
        .map(|s| s.into())
        .unwrap_or_else(|_| "/data/local/tmp/arrow_escape".into());

    if let Ok(vm) = env.get_java_vm() {
        platform::init_android(vm, activity, dir_str.clone());
    }

    let _ = ENGINE.get_or_init(|| Mutex::new(EngineState::new(dir_str, density)));
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeSurfaceCreated(
    _env: JNIEnv,
    _cls: JClass,
) {
    with_engine(|st| {
        st.renderer = None;
        if let Some(ref mut sess) = st.session {
            sess.static_dirty = true;
        }
        let gl = Arc::new(unsafe {
            glow::Context::from_loader_function(|name| {
                let Ok(cstr) = CString::new(name) else {
                    return std::ptr::null();
                };
                eglGetProcAddress(cstr.as_ptr())
            })
        });
        st.gl = Some(gl);
        log::info!("OpenGL ES 3.0 BoardRenderer surface ready");
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeSurfaceChanged(
    _env: JNIEnv,
    _cls: JClass,
    width: jint,
    height: jint,
) {
    with_engine(|st| {
        st.width_px = width.max(1) as u32;
        st.height_px = height.max(1) as u32;
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeDrawFrame(
    _env: JNIEnv,
    _cls: JClass,
) -> jboolean {
    if with_engine(|st| st.draw_frame()).unwrap_or(false) {
        1
    } else {
        0
    }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeTouch(
    _env: JNIEnv,
    _cls: JClass,
    action: jint,
    pointer_id: jlong,
    x_px: jfloat,
    y_px: jfloat,
) -> jboolean {
    let dirty = with_engine(|st| {
        st.handle_touch(action, pointer_id as u64, x_px, y_px);
        st.ui_dirty
    })
    .unwrap_or(false);
    if dirty { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeSetBoardState(
    _env: JNIEnv,
    _cls: JClass,
    visible: jboolean,
    paused: jboolean,
    top_inset_px: jfloat,
    bottom_inset_px: jfloat,
) {
    with_engine(|st| {
        st.board_visible = visible != 0;
        st.paused = paused != 0;
        st.board_top_px = top_inset_px.max(0.0);
        st.board_bottom_px = bottom_inset_px.max(0.0);
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeGetSnapshotJson(
    env: JNIEnv,
    _cls: JClass,
) -> jstring {
    let json = with_engine(|st| {
        let snap = st.build_snapshot();
        st.ui_dirty = false;
        serde_json::to_string(&snap).unwrap_or_else(|_| "{}".into())
    })
    .unwrap_or_else(|| "{}".into());

    env.new_string(json)
        .map(|s| s.into_raw())
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeStartLevel(
    _env: JNIEnv,
    _cls: JClass,
    level_num: jlong,
) -> jboolean {
    let ok = with_engine(|st| st.start_level_internal(level_num.max(1) as u64, None, None))
        .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeStartDaily(
    _env: JNIEnv,
    _cls: JClass,
    day: jint,
) -> jboolean {
    let ok = with_engine(|st| {
        let seeds = st.progress.ensure_daily_month();
        let now = Local::now().date_naive();
        let d = day.clamp(1, 31) as u32;
        let key = format!("{:04}-{:02}-{:02}", now.year(), now.month(), d);
        let seed = seeds.get(&d).copied().unwrap_or(d as u64 * 104729);
        st.start_level_internal(25, None, Some((key, seed)))
    })
    .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeStartSandbox(
    _env: JNIEnv,
    _cls: JClass,
    level_num: jlong,
    grid_size: jint,
) -> jboolean {
    let lvl = level_num.max(4) as u64;
    let gs = grid_size.clamp(10, 40) as u8;
    let ok = with_engine(|st| st.start_level_internal(lvl, Some(gs), None))
        .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeRestartLevel(
    _env: JNIEnv,
    _cls: JClass,
) {
    with_engine(|st| {
        st.progress.refresh_hearts();
        if st.progress.effective_lives() <= 0 {
            st.need_heart_dialog_seq += 1;
            st.ui_dirty = true;
            return;
        }
        if let Some(ref mut sess) = st.session {
            sess.reset();
            let lvl = sess.level.level_number;
            let arrow_count = sess.level.arrows.len();
            let grid_size = sess.level.grid_size;
            st.camera_zoom = 1.0;
            st.camera_pan_px = (0.0, 0.0);
            st.camera_focus_target = None;
            st.active_touches.clear();
            st.complete_info = None;
            st.game_over = false;
            st.game_over_timeout = false;
            st.show_deadlock = false;
            st.inspecting_deadlock = false;
            st.paused = false;
            if st.progress.time_limit_enabled && lvl > 15 {
                let secs = (90.0 + arrow_count as f32 * 2.2).clamp(90.0, 360.0);
                st.total_time = secs;
                st.time_remaining = secs;
            } else {
                st.total_time = 0.0;
                st.time_remaining = 0.0;
            }
            st.last_sec_emitted = st.time_remaining.ceil() as i32;
            st.auto_zoom_target = if grid_size >= 22 || arrow_count >= 70 {
                Some(1.30)
            } else {
                None
            };
            st.ui_dirty = true;
        }
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeExitLevel(
    _env: JNIEnv,
    _cls: JClass,
) {
    with_engine(|st| {
        st.session = None;
        st.board_visible = false;
        st.paused = false;
        st.complete_info = None;
        st.game_over = false;
        st.show_deadlock = false;
        st.ui_dirty = true;
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeUseHint(
    _env: JNIEnv,
    _cls: JClass,
) -> jboolean {
    let ok = with_engine(|st| {
        if st.progress.hints == 0 {
            st.push_toast("No hints left — check the Shop!");
            return false;
        }
        if let Some(ref mut sess) = st.session {
            if sess.trigger_hint().is_some() {
                st.progress.hints -= 1;
                st.progress.save();
                st.show_deadlock = false;
                if st.progress.sound_enabled {
                    platform::play_click();
                }
                st.ui_dirty = true;
                return true;
            }
        }
        st.push_toast("No safe arrow available right now");
        false
    })
    .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeResetCamera(
    _env: JNIEnv,
    _cls: JClass,
) {
    with_engine(|st| {
        st.auto_zoom_target = None;
        st.camera_focus_target = None;
        st.camera_zoom = 1.0;
        st.camera_pan_px = (0.0, 0.0);
        st.ui_dirty = true;
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeReviveWithCoins(
    _env: JNIEnv,
    _cls: JClass,
) -> jboolean {
    let ok = with_engine(|st| {
        if st.progress.coins < 50 {
            st.push_toast("Need 50 coins to revive!");
            return false;
        }
        st.progress.coins -= 50;
        st.progress.save();
        if let Some(ref mut sess) = st.session {
            sess.lives = 1;
            sess.is_game_over = false;
        }
        if st.game_over_timeout {
            st.time_remaining = 60.0;
            st.total_time = st.total_time.max(60.0);
        }
        st.game_over = false;
        st.game_over_timeout = false;
        st.ui_dirty = true;
        true
    })
    .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeDismissDeadlockInspect(
    _env: JNIEnv,
    _cls: JClass,
) {
    with_engine(|st| {
        st.show_deadlock = false;
        st.inspecting_deadlock = true;
        st.ui_dirty = true;
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeEquipSkin(
    mut env: JNIEnv,
    _cls: JClass,
    skin_id: JString,
) {
    let id: String = env.get_string(&skin_id).map(|s| s.into()).unwrap_or_else(|_| "classic".into());
    with_engine(|st| {
        st.progress.equipped_skin = id.clone();
        st.progress.save();
        if let Some(ref mut sess) = st.session {
            sess.skin = ArrowSkin::from_str(&id);
            sess.static_dirty = true;
        }
        st.ui_dirty = true;
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeShopPurchase(
    _env: JNIEnv,
    _cls: JClass,
    item_code: jint,
) -> jboolean {
    // 1: Daily coins (+20), 2: Full refill (250c), 3: Single Heart (80c), 4: Single Hint (100c), 5: 3 Hints (250c)
    let ok = with_engine(|st| {
        match item_code {
            1 => {
                if st.progress.has_unclaimed_daily_coin() {
                    st.progress.claim_daily_coin();
                    st.push_toast("Claimed +20 coins!");
                    return true;
                }
                false
            }
            2 => {
                if st.progress.effective_lives() >= MAX_LIVES {
                    st.push_toast("Hearts are already full!");
                    return false;
                }
                if st.progress.coins >= 250 {
                    st.progress.coins -= 250;
                    st.progress.add_heart(MAX_LIVES);
                    st.push_toast("Hearts refilled!");
                    return true;
                }
                st.push_toast("Not enough coins!");
                false
            }
            3 => {
                if st.progress.effective_lives() >= MAX_LIVES {
                    st.push_toast("Hearts are already full!");
                    return false;
                }
                if st.progress.coins >= 80 {
                    st.progress.coins -= 80;
                    st.progress.add_heart(1);
                    st.push_toast("+1 Heart added!");
                    return true;
                }
                st.push_toast("Not enough coins!");
                false
            }
            4 => {
                if st.progress.coins >= 100 {
                    st.progress.coins -= 100;
                    st.progress.hints += 1;
                    st.progress.save();
                    st.push_toast("+1 Hint added!");
                    return true;
                }
                st.push_toast("Not enough coins!");
                false
            }
            5 => {
                if st.progress.coins >= 250 {
                    st.progress.coins -= 250;
                    st.progress.hints += 3;
                    st.progress.save();
                    st.push_toast("+3 Hints added!");
                    return true;
                }
                st.push_toast("Not enough coins!");
                false
            }
            _ => false,
        }
    })
    .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeClaimStreakReward(
    _env: JNIEnv,
    _cls: JClass,
) -> jboolean {
    let ok = with_engine(|st| {
        let r = st.progress.claim_streak_reward();
        if r[0] > 0 || r[1] > 0 || r[2] > 0 {
            st.push_toast(format!("Claimed Day {} reward (+{} coins)!", st.progress.current_streak_day_in_cycle(), r[0]));
            true
        } else {
            false
        }
    })
    .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeSetSetting(
    mut env: JNIEnv,
    _cls: JClass,
    key: JString,
    value: jint,
) {
    let k: String = env.get_string(&key).map(|s| s.into()).unwrap_or_default();
    with_engine(|st| {
        match k.as_str() {
            "sound" => st.progress.sound_enabled = value != 0,
            "music" => {
                st.progress.music_enabled = value != 0;
                platform::set_music_enabled(st.progress.music_enabled);
            }
            "vibration" => st.progress.vibration_enabled = value != 0,
            "time_limit" => st.progress.time_limit_enabled = value != 0,
            "show_fps" => st.progress.show_fps = value != 0,
            "arrow_speed" => {
                st.progress.arrow_speed_index = value.clamp(0, 2) as u8;
                if let Some(ref mut sess) = st.session {
                    sess.arrow_speed_index = st.progress.arrow_speed_index;
                }
            }
            "demo_mode" => st.progress.demo_mode = value != 0,
            "toggle_audio" => {
                let on = !(st.progress.sound_enabled || st.progress.music_enabled);
                st.progress.sound_enabled = on;
                st.progress.music_enabled = on;
                platform::set_music_enabled(on);
            }
            _ => {}
        }
        st.progress.save();
        st.ui_dirty = true;
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeResetProgress(
    _env: JNIEnv,
    _cls: JClass,
) {
    with_engine(|st| {
        st.progress.reset_progress();
        st.push_toast("Progress reset to Level 1");
    });
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeUnlockDevMode(
    mut env: JNIEnv,
    _cls: JClass,
    pin: JString,
) -> jboolean {
    let p: String = env.get_string(&pin).map(|s| s.into()).unwrap_or_default();
    let ok = with_engine(|st| {
        if p == "764462" {
            st.dev_unlocked = true;
            st.ui_dirty = true;
            true
        } else {
            st.push_toast("Wrong Dev PIN");
            false
        }
    })
    .unwrap_or(false);
    if ok { 1 } else { 0 }
}

#[no_mangle]
pub extern "C" fn Java_com_arrowx_escape_NativeBridge_nativeDevAction(
    _env: JNIEnv,
    _cls: JClass,
    action: jint,
    arg: jlong,
) {
    with_engine(|st| {
        if !st.dev_unlocked {
            return;
        }
        match action {
            // 1: unlock & jump level, 2: add coins, 3: add hints, 4: unlock all 500
            1 => {
                let lvl = arg.max(1) as u64;
                st.progress.highest_unlocked_level = st.progress.highest_unlocked_level.max(lvl);
                st.progress.current_level = lvl;
                st.progress.save();
                st.ui_dirty = true;
            }
            2 => {
                st.progress.coins += arg.max(0) as u32;
                st.progress.save();
                st.ui_dirty = true;
            }
            3 => {
                st.progress.hints += arg.max(0) as u32;
                st.progress.save();
                st.ui_dirty = true;
            }
            4 => {
                st.progress.highest_unlocked_level = 500;
                st.progress.save();
                st.push_toast("All 500 levels unlocked!");
            }
            _ => {}
        }
    });
}
