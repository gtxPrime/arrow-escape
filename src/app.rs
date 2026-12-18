use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::Instant;

use egui::{
    Align, Align2, Color32, CornerRadius, FontData, FontDefinitions, FontFamily, FontId,
    Layout, Pos2, Rect, RichText, ScrollArea, Sense, Stroke, StrokeKind, Ui, Vec2,
};

use crate::board_renderer::BoardRenderer;
use crate::codec::LevelBinaryArchive;
use crate::game_engine::{ArrowSkin, GameSession, TapOutcome};
use crate::level_gen::LevelGenerator;
use crate::model::{level_type_for, LevelData, LevelType, MAX_LIVES};
use crate::persistence::{LevelResult, ProgressState};
use crate::platform::{self, SafeAreaInsets};
use crate::ui_widgets::{
    action_game_button, cream_ribbon_modal, paint_icon, paint_menu_background, paint_ribbon_header,
    paint_rounded_gradient, paint_vertical_gradient, play_now_button, purple_circle_button,
    purple_pill_button, purple_switch, resource_pill, wavy_progress_bar, VectorIcon,
};

static LEVELS_BIN: &[u8] = include_bytes!("../assets/levels.bin");
static FONT_BOLD: &[u8] = include_bytes!("../assets/fonts/Poppins-Bold.ttf");
static FONT_BLACK: &[u8] = include_bytes!("../assets/fonts/Poppins-ExtraBold.ttf");

// Brand Palette matching original app
const BG_TOP: Color32 = Color32::from_rgb(0x1A, 0x0A, 0x3C);
const BG_MID: Color32 = Color32::from_rgb(0x1E, 0x10, 0x45);
const BG_BOTTOM: Color32 = Color32::from_rgb(0x12, 0x08, 0x30);
const SURFACE: Color32 = Color32::from_rgb(0x2A, 0x1A, 0x5E);
const SURFACE_LIGHT: Color32 = Color32::from_rgb(0x3D, 0x28, 0x80);
const PURPLE: Color32 = Color32::from_rgb(0x7B, 0x2F, 0xBE);
const PURPLE_DARK: Color32 = Color32::from_rgb(0x4A, 0x1A, 0x8C);
const PURPLE_RIB_TOP: Color32 = Color32::from_rgb(0x8B, 0x3E, 0xE8);
const PURPLE_RIB_BOT: Color32 = Color32::from_rgb(0x5B, 0x1A, 0xA8);
const PURPLE_RIB_TAIL: Color32 = Color32::from_rgb(0x6B, 0x24, 0xBF);
const GOLD: Color32 = Color32::from_rgb(0xF5, 0xA6, 0x23);
const GREEN: Color32 = Color32::from_rgb(0x2E, 0xCC, 0x71);
const GREEN_DARK: Color32 = Color32::from_rgb(0x27, 0xAE, 0x60);
const RED: Color32 = Color32::from_rgb(0xE7, 0x4C, 0x3C);
const CREAM_INNER: Color32 = Color32::from_rgb(0xFF, 0xFD, 0xF8);
const CREAM_BORDER: Color32 = Color32::from_rgb(0xEB, 0xE0, 0xCC);
const TEXT_DARK: Color32 = Color32::from_rgb(0x2C, 0x19, 0x4D);
const TEXT_SUB_DARK: Color32 = Color32::from_rgb(0x6B, 0x58, 0x85);
const TEXT_MUTED: Color32 = Color32::from_rgb(0x9E, 0x8F, 0xBF);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Screen {
    MainMenu,
    LevelSelect,
    DailyChallenge,
    Playing,
}

#[derive(Debug, Clone, Copy)]
pub struct TouchPoint {
    pub pos_dp: Pos2,
    pub down_pos_dp: Pos2,
    pub down_time: f64,
    pub moved: bool,
    pub preview_active: bool,
    pub down_arrow: Option<usize>,
}

#[derive(Debug, Clone, Copy)]
pub struct BoardLayout {
    viewport_dp: Rect,
    origin_x_dp: f32,
    origin_y_dp: f32,
    cell_dp: f32,
    min_c: f32,
    max_c: f32,
    min_r: f32,
    max_r: f32,
}

pub struct ArrowEscapeApp {
    pub screen: Screen,
    pub progress: ProgressState,
    pub generator: LevelGenerator,
    pub session: Option<Arc<Mutex<GameSession>>>,
    pub board_renderer: Arc<Mutex<Option<BoardRenderer>>>,

    // Camera & gesture state
    pub camera_zoom: f32,
    pub camera_pan: Vec2,
    pub auto_zoom_target: Option<f32>,
    pub active_touches: HashMap<u64, TouchPoint>,
    pub last_board_layout: Option<BoardLayout>,

    // Level metadata
    pub is_daily_challenge: bool,
    pub daily_date_key: Option<String>,
    pub is_sandbox: bool,
    pub sandbox_grid_size: u8,
    pub time_remaining: f32,
    pub total_time: f32,

    // Modals
    pub show_settings: bool,
    pub show_shop: bool,
    pub shop_tab: usize,
    pub show_how_to_play: bool,
    pub show_dev_menu: bool,
    pub dev_key_input: String,
    pub dev_unlocked: bool,
    pub dev_level_input: String,
    pub dev_sandbox_grid: u8,
    pub show_restart_confirm: bool,
    pub show_exit_confirm: bool,
    pub show_complete: bool,
    pub complete_stars: u8,
    pub complete_reward: u32,
    pub complete_max_streak: u32,
    pub show_game_over: bool,
    pub game_over_timeout: bool,
    pub show_deadlock: bool,
    pub inspecting_deadlock: bool,
    pub show_heart_dialog: bool,
    pub show_reset_confirm: bool,
    pub toast_msg: Option<(String, f32)>,

    // Telemetry
    start_instant: Instant,
    last_frame_instant: Instant,
    fps_accum_time: f32,
    fps_frames: u32,
    pub current_fps: f32,
    pub frame_ms: f32,
    pub worst_frame_ms: f32,
    worst_accum: f32,
    title_taps: u8,
    last_title_tap: f64,
}

impl ArrowEscapeApp {
    pub fn new() -> Self {
        let data_dir = platform::app_data_dir();
        let progress = ProgressState::load_or_create(data_dir);
        platform::set_music_enabled(progress.music_enabled);

        let now = Instant::now();
        Self {
            screen: Screen::MainMenu,
            progress,
            generator: LevelGenerator::new(),
            session: None,
            board_renderer: Arc::new(Mutex::new(None)),
            camera_zoom: 1.0,
            camera_pan: Vec2::ZERO,
            auto_zoom_target: None,
            active_touches: HashMap::new(),
            last_board_layout: None,
            is_daily_challenge: false,
            daily_date_key: None,
            is_sandbox: false,
            sandbox_grid_size: 20,
            time_remaining: 0.0,
            total_time: 0.0,
            show_settings: false,
            show_shop: false,
            shop_tab: 0,
            show_how_to_play: false,
            show_dev_menu: false,
            dev_key_input: String::new(),
            dev_unlocked: false,
            dev_level_input: "1".to_string(),
            dev_sandbox_grid: 20,
            show_restart_confirm: false,
            show_exit_confirm: false,
            show_complete: false,
            complete_stars: 3,
            complete_reward: 0,
            complete_max_streak: 0,
            show_game_over: false,
            game_over_timeout: false,
            show_deadlock: false,
            inspecting_deadlock: false,
            show_heart_dialog: false,
            show_reset_confirm: false,
            toast_msg: None,
            start_instant: now,
            last_frame_instant: now,
            fps_accum_time: 0.0,
            fps_frames: 0,
            current_fps: 60.0,
            frame_ms: 16.6,
            worst_frame_ms: 16.6,
            worst_accum: 0.0,
            title_taps: 0,
            last_title_tap: 0.0,
        }
    }

    pub fn install_fonts(ctx: &egui::Context) {
        let mut fonts = FontDefinitions::default();
        if !FONT_BOLD.is_empty() {
            fonts.font_data.insert(
                "poppins_bold".to_owned(),
                Arc::new(FontData::from_static(FONT_BOLD)),
            );
            fonts
                .families
                .entry(FontFamily::Proportional)
                .or_default()
                .insert(0, "poppins_bold".to_owned());
        }
        let prop_list = fonts
            .families
            .get(&FontFamily::Proportional)
            .cloned()
            .unwrap_or_default();
        let mut black_list = prop_list.clone();
        if !FONT_BLACK.is_empty() {
            fonts.font_data.insert(
                "poppins_black".to_owned(),
                Arc::new(FontData::from_static(FONT_BLACK)),
            );
            black_list.insert(0, "poppins_black".to_owned());
        }
        fonts.families.insert(FontFamily::Name("Black".into()), black_list);
        fonts.families.insert(FontFamily::Name("Regular".into()), prop_list);
        ctx.set_fonts(fonts);
    }

    pub fn load_level(&mut self, level_number: u64, sandbox_grid: Option<u8>, daily: Option<(String, u64)>) {
        self.progress.refresh_hearts();
        if self.progress.effective_lives() <= 0 {
            self.show_heart_dialog = true;
            return;
        }

        let level: LevelData = if let Some((ref key, seed)) = daily {
            self.is_daily_challenge = true;
            self.daily_date_key = Some(key.clone());
            self.is_sandbox = false;
            self.generator.generate_daily_challenge(seed)
        } else if let Some(gs) = sandbox_grid {
            self.is_daily_challenge = false;
            self.daily_date_key = None;
            self.is_sandbox = true;
            self.sandbox_grid_size = gs;
            self.generator.generate_level(level_number, Some(gs), None, false)
        } else {
            self.is_daily_challenge = false;
            self.daily_date_key = None;
            self.is_sandbox = false;
            LevelBinaryArchive::from_bytes(LEVELS_BIN)
                .ok()
                .and_then(|arch| arch.decode_level_by_number(level_number))
                .unwrap_or_else(|| self.generator.generate_level(level_number, None, None, false))
        };

        let grid_size = level.grid_size;
        let arrow_count = level.arrows.len();
        let skin = ArrowSkin::from_str(&self.progress.equipped_skin);
        let speed = self.progress.arrow_speed_index;
        let session = GameSession::new(level, skin, speed);

        self.session = Some(Arc::new(Mutex::new(session)));
        self.screen = Screen::Playing;
        self.camera_zoom = 1.0;
        self.camera_pan = Vec2::ZERO;
        self.active_touches.clear();
        self.clear_all_modals();

        if self.progress.time_limit_enabled && level_number > 15 {
            let secs = (90.0 + arrow_count as f32 * 2.2).clamp(90.0, 360.0);
            self.total_time = secs;
            self.time_remaining = secs;
        } else {
            self.total_time = 0.0;
            self.time_remaining = 0.0;
        }

        if grid_size >= 22 || arrow_count >= 70 {
            self.auto_zoom_target = Some(1.30);
        } else {
            self.auto_zoom_target = None;
        }
    }

    fn clear_all_modals(&mut self) {
        self.show_settings = false;
        self.show_shop = false;
        self.show_how_to_play = false;
        self.show_dev_menu = false;
        self.show_restart_confirm = false;
        self.show_exit_confirm = false;
        self.show_complete = false;
        self.show_game_over = false;
        self.game_over_timeout = false;
        self.show_deadlock = false;
        self.inspecting_deadlock = false;
        self.show_heart_dialog = false;
        self.show_reset_confirm = false;
    }

    fn any_modal_open(&self) -> bool {
        self.show_settings
            || self.show_shop
            || self.show_how_to_play
            || self.show_dev_menu
            || self.show_restart_confirm
            || self.show_exit_confirm
            || self.show_complete
            || self.show_game_over
            || self.show_deadlock
            || self.show_heart_dialog
            || self.show_reset_confirm
    }

    pub fn handle_raw_touch(&mut self, action: i32, pointer_id: u64, pos_dp: Pos2) {
        if self.screen != Screen::Playing || self.any_modal_open() {
            self.active_touches.clear();
            return;
        }
        let Some(layout) = self.last_board_layout else {
            return;
        };
        let now = self.start_instant.elapsed().as_secs_f64();

        match action {
            0 => {
                if !layout.viewport_dp.contains(pos_dp) {
                    return;
                }
                self.auto_zoom_target = None;
                let down_arrow = if self.active_touches.is_empty() {
                    let gx = (pos_dp.x - layout.origin_x_dp) / layout.cell_dp;
                    let gy = (pos_dp.y - layout.origin_y_dp) / layout.cell_dp;
                    self.session
                        .as_ref()
                        .and_then(|s| s.lock().ok())
                        .and_then(|sess| sess.resolve_arrow_at(gx, gy))
                } else {
                    if let Some(ref s_arc) = self.session {
                        if let Ok(mut s) = s_arc.lock() {
                            s.clear_preview();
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
                        pos_dp,
                        down_pos_dp: pos_dp,
                        down_time: now,
                        moved: !self.active_touches.is_empty(),
                        preview_active: false,
                        down_arrow,
                    },
                );
            }
            1 => {
                if self.active_touches.len() >= 2 {
                    let mut keys: Vec<u64> = self.active_touches.keys().copied().collect();
                    keys.sort_unstable();
                    let (k0, k1) = (keys[0], keys[1]);
                    if pointer_id != k0 && pointer_id != k1 {
                        if let Some(tp) = self.active_touches.get_mut(&pointer_id) {
                            tp.pos_dp = pos_dp;
                        }
                        return;
                    }
                    let p0_old = self.active_touches[&k0].pos_dp;
                    let p1_old = self.active_touches[&k1].pos_dp;
                    let old_mid = p0_old.lerp(p1_old, 0.5);
                    let old_dist = p0_old.distance(p1_old).max(1.0);

                    if let Some(tp) = self.active_touches.get_mut(&pointer_id) {
                        tp.pos_dp = pos_dp;
                        tp.moved = true;
                    }

                    let p0_new = self.active_touches[&k0].pos_dp;
                    let p1_new = self.active_touches[&k1].pos_dp;
                    let new_mid = p0_new.lerp(p1_new, 0.5);
                    let new_dist = p0_new.distance(p1_new).max(1.0);

                    let scale = (new_dist / old_dist).clamp(0.85, 1.18);
                    let old_zoom = self.camera_zoom;
                    let new_zoom = (old_zoom * scale).clamp(0.75, 4.0);
                    let factor = new_zoom / old_zoom;

                    let center = layout.viewport_dp.center();
                    let rel_old = old_mid - center;
                    self.camera_pan = (self.camera_pan - rel_old) * factor + rel_old + (new_mid - old_mid);
                    self.camera_zoom = new_zoom;
                    self.clamp_pan(&layout);
                } else if let Some(tp) = self.active_touches.get_mut(&pointer_id) {
                    let delta = pos_dp - tp.pos_dp;
                    tp.pos_dp = pos_dp;
                    if !tp.moved && pos_dp.distance(tp.down_pos_dp) > 10.0 {
                        tp.moved = true;
                        tp.preview_active = false;
                        if let Some(ref s_arc) = self.session {
                            if let Ok(mut s) = s_arc.lock() {
                                s.clear_preview();
                            }
                        }
                    }
                    if tp.moved {
                        self.camera_pan += delta;
                        self.clamp_pan(&layout);
                    }
                }
            }
            2 => {
                let removed = self.active_touches.remove(&pointer_id);
                if let Some(ref s_arc) = self.session {
                    if let Ok(mut s) = s_arc.lock() {
                        s.clear_preview();
                    }
                }
                if let Some(tp) = removed {
                    if !tp.moved && !tp.preview_active && self.active_touches.is_empty() {
                        let target = tp.down_arrow.or_else(|| {
                            let gx = (pos_dp.x - layout.origin_x_dp) / layout.cell_dp;
                            let gy = (pos_dp.y - layout.origin_y_dp) / layout.cell_dp;
                            self.session
                                .as_ref()
                                .and_then(|s| s.lock().ok())
                                .and_then(|sess| sess.resolve_arrow_at(gx, gy))
                        });
                        if let Some(idx) = target {
                            self.execute_arrow_tap(idx, &layout);
                        }
                    }
                }
            }
            _ => {
                self.active_touches.remove(&pointer_id);
                if let Some(ref s_arc) = self.session {
                    if let Ok(mut s) = s_arc.lock() {
                        s.clear_preview();
                    }
                }
            }
        }
    }

    fn clamp_pan(&mut self, layout: &BoardLayout) {
        let half_w = ((layout.max_c - layout.min_c + 1.0) * layout.cell_dp * 0.5).max(80.0);
        let half_h = ((layout.max_r - layout.min_r + 1.0) * layout.cell_dp * 0.5).max(80.0);
        self.camera_pan.x = self.camera_pan.x.clamp(-half_w, half_w);
        self.camera_pan.y = self.camera_pan.y.clamp(-half_h, half_h);
    }

    fn execute_arrow_tap(&mut self, arrow_idx: usize, layout: &BoardLayout) {
        let margin_cells = ((layout.viewport_dp.width().max(layout.viewport_dp.height())) / layout.cell_dp.max(1.0)) * 0.6;
        let outcome_events = {
            let Some(ref s_arc) = self.session else { return };
            let Ok(mut sess) = s_arc.lock() else { return };
            sess.tap_arrow(arrow_idx, margin_cells)
        };

        let (outcome, events) = outcome_events;
        match outcome {
            TapOutcome::Exited => {
                if self.progress.sound_enabled {
                    platform::play_exit();
                }
                if self.progress.vibration_enabled {
                    platform::vibrate_light();
                }
            }
            TapOutcome::Blocked => {
                if self.progress.vibration_enabled {
                    platform::vibrate_medium();
                }
                if events.game_over {
                    self.progress.consume_heart();
                    self.show_game_over = true;
                    self.game_over_timeout = false;
                }
            }
            TapOutcome::Ignored => {}
        }
    }

    pub fn handle_back_pressed(&mut self) -> bool {
        if self.show_reset_confirm {
            self.show_reset_confirm = false;
            return true;
        }
        if self.show_how_to_play {
            self.show_how_to_play = false;
            return true;
        }
        if self.show_shop {
            self.show_shop = false;
            return true;
        }
        if self.show_settings {
            self.show_settings = false;
            return true;
        }
        if self.show_dev_menu {
            self.show_dev_menu = false;
            return true;
        }
        if self.show_restart_confirm {
            self.show_restart_confirm = false;
            return true;
        }
        if self.show_exit_confirm {
            self.show_exit_confirm = false;
            return true;
        }
        match self.screen {
            Screen::Playing => {
                if !self.show_complete && !self.show_game_over {
                    self.show_exit_confirm = true;
                }
                true
            }
            Screen::LevelSelect | Screen::DailyChallenge => {
                self.screen = Screen::MainMenu;
                true
            }
            Screen::MainMenu => false,
        }
    }

    pub fn update_and_draw(&mut self, ctx: &egui::Context, safe: SafeAreaInsets) {
        let now = Instant::now();
        let raw_dt = (now - self.last_frame_instant).as_secs_f32().max(0.0);
        self.last_frame_instant = now;

        self.fps_accum_time += raw_dt;
        self.fps_frames += 1;
        let cur_ms = raw_dt * 1000.0;
        if cur_ms > self.worst_accum {
            self.worst_accum = cur_ms;
        }
        if self.fps_accum_time >= 0.5 {
            self.current_fps = (self.fps_frames as f32 / self.fps_accum_time).round();
            self.frame_ms = (self.fps_accum_time / self.fps_frames as f32) * 1000.0;
            self.worst_frame_ms = self.worst_accum;
            self.fps_accum_time = 0.0;
            self.fps_frames = 0;
            self.worst_accum = 0.0;
        }

        if let Some((_, ref mut t)) = self.toast_msg {
            *t -= raw_dt;
            if *t <= 0.0 {
                self.toast_msg = None;
            }
        }

        let mut animating = false;
        if self.screen == Screen::Playing {
            let elapsed_sec = self.start_instant.elapsed().as_secs_f64();
            if self.active_touches.len() == 1 && !self.any_modal_open() {
                if let Some(tp) = self.active_touches.values_mut().next() {
                    if !tp.moved && !tp.preview_active && (elapsed_sec - tp.down_time) >= 0.28 {
                        tp.preview_active = true;
                        if let Some(idx) = tp.down_arrow {
                            if let Some(ref s_arc) = self.session {
                                if let Ok(mut s) = s_arc.lock() {
                                    s.start_preview(idx);
                                }
                            }
                        }
                    }
                }
            }

            if let Some(target_z) = self.auto_zoom_target {
                let diff = target_z - self.camera_zoom;
                if diff.abs() < 0.005 {
                    self.camera_zoom = target_z;
                    self.auto_zoom_target = None;
                } else {
                    self.camera_zoom += diff * (raw_dt * 4.0).min(1.0);
                    animating = true;
                }
            }

            if self.total_time > 0.0 && !self.any_modal_open() && !self.inspecting_deadlock {
                self.time_remaining = (self.time_remaining - raw_dt).max(0.0);
                if self.time_remaining <= 0.0 {
                    self.progress.consume_heart();
                    self.show_game_over = true;
                    self.game_over_timeout = true;
                }
            }

            let mut completed_info = None;
            let mut deadlocked_flag = false;
            if let Some(ref s_arc) = self.session {
                if let Ok(mut sess) = s_arc.lock() {
                    let events = sess.tick(raw_dt);
                    animating |= sess.has_active_animations() || sess.skin == ArrowSkin::LiquidNeon;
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
            }

            if let Some((lvl_num, lives_lost, total_arr, moves_used, max_streak)) = completed_info {
                self.on_level_completed(lvl_num, lives_lost, total_arr, moves_used, max_streak);
            }
            if deadlocked_flag && !self.show_deadlock && !self.inspecting_deadlock {
                self.show_deadlock = true;
            }
        }

        if animating
            || self.progress.show_fps
            || self.toast_msg.is_some()
            || self.total_time > 0.0
            || self.screen == Screen::MainMenu
        {
            ctx.request_repaint();
        }

        egui::CentralPanel::default()
            .frame(egui::Frame::NONE)
            .show(ctx, |ui| {
                let rect = ui.max_rect();
                if self.screen == Screen::MainMenu {
                    paint_menu_background(ui.painter(), rect);
                } else {
                    paint_vertical_gradient(ui.painter(), rect, BG_TOP, BG_MID, BG_BOTTOM);
                }

                let content_rect = Rect::from_min_max(
                    Pos2::new(rect.left() + safe.left, rect.top() + safe.top),
                    Pos2::new(rect.right() - safe.right, rect.bottom() - safe.bottom),
                );
                let mut child_ui = ui.new_child(egui::UiBuilder::new().max_rect(content_rect));

                match self.screen {
                    Screen::MainMenu => self.ui_main_menu(&mut child_ui),
                    Screen::LevelSelect => self.ui_level_select(&mut child_ui),
                    Screen::DailyChallenge => self.ui_daily_challenge(&mut child_ui),
                    Screen::Playing => self.ui_playing(&mut child_ui),
                }

                if self.show_settings {
                    self.ui_settings_modal(ctx);
                }
                if self.show_reset_confirm {
                    self.ui_reset_confirm_modal(ctx);
                }
                if self.show_shop {
                    self.ui_shop_modal(ctx);
                }
                if self.show_how_to_play {
                    self.ui_how_to_play_modal(ctx);
                }
                if self.show_dev_menu {
                    self.ui_dev_menu_modal(ctx);
                }
                if self.show_restart_confirm {
                    self.ui_restart_modal(ctx);
                }
                if self.show_exit_confirm {
                    self.ui_exit_modal(ctx);
                }
                if self.show_complete {
                    self.ui_complete_modal(ctx);
                }
                if self.show_game_over {
                    self.ui_game_over_modal(ctx);
                }
                if self.show_deadlock {
                    self.ui_deadlock_modal(ctx);
                }
                if self.show_heart_dialog {
                    self.ui_heart_required_modal(ctx);
                }

                if let Some((ref msg, _)) = self.toast_msg {
                    egui::Area::new(egui::Id::new("toast_overlay"))
                        .anchor(Align2::CENTER_BOTTOM, Vec2::new(0.0, -(safe.bottom + 72.0)))
                        .interactable(false)
                        .show(ctx, |ui| {
                            egui::Frame::NONE
                                .fill(Color32::from_rgba_unmultiplied(30, 14, 60, 235))
                                .stroke(Stroke::new(1.5_f32, GOLD))
                                .corner_radius(CornerRadius::same(16))
                                .inner_margin(egui::Margin::symmetric(18, 10))
                                .show(ui, |ui| {
                                    ui.label(RichText::new(msg).color(Color32::WHITE).size(14.0));
                                });
                        });
                }

                if self.progress.show_fps {
                    egui::Area::new(egui::Id::new("fps_overlay"))
                        .anchor(Align2::LEFT_BOTTOM, Vec2::new(safe.left + 12.0, -(safe.bottom + 12.0)))
                        .interactable(false)
                        .show(ctx, |ui| {
                            egui::Frame::NONE
                                .fill(Color32::from_rgba_unmultiplied(12, 6, 28, 210))
                                .stroke(Stroke::new(1.0_f32, Color32::from_white_alpha(45)))
                                .corner_radius(CornerRadius::same(10))
                                .inner_margin(egui::Margin::symmetric(10, 6))
                                .show(ui, |ui| {
                                    let fps_col = if self.current_fps >= 55.0 {
                                        GREEN
                                    } else if self.current_fps >= 35.0 {
                                        GOLD
                                    } else {
                                        RED
                                    };
                                    ui.label(
                                        RichText::new(format!(
                                            "{:.0} FPS | {:.1}ms (max {:.1}ms)",
                                            self.current_fps, self.frame_ms, self.worst_frame_ms
                                        ))
                                        .color(fps_col)
                                        .size(11.5),
                                    );
                                });
                        });
                }
            });
    }

    fn on_level_completed(&mut self, level_number: u64, lives_lost: u32, total_arrows: usize, moves_used: u32, max_streak: u32) {
        if self.progress.vibration_enabled {
            platform::vibrate_light();
        }
        let stars = ProgressState::calculate_stars(lives_lost, total_arrows, moves_used);
        let reward = if self.is_daily_challenge {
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

        self.complete_stars = stars;
        self.complete_reward = reward;
        self.complete_max_streak = max_streak;
        self.show_complete = true;
    }

    // ── Main Menu (1:1 match with main_menu_screen.dart) ──────────────────────

    fn ui_main_menu(&mut self, ui: &mut Ui) {
        let w = ui.available_width();
        let h = ui.available_height();
        let pulse = ((self.start_instant.elapsed().as_secs_f32() * 4.5).sin() + 1.0) * 0.5;
        let today = ProgressState::today_key();
        let daily_done = self.progress.daily_challenge_results.contains_key(&today);

        // Top Bar: Settings + Daily Calendar | Coin Pill + Heart Pill
        ui.add_space(10.0);
        ui.horizontal(|ui| {
            ui.add_space(16.0);
            if purple_circle_button(ui, 42.0, VectorIcon::Settings, None, None).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.show_settings = true;
            }
            ui.add_space(10.0);
            if purple_circle_button(
                ui,
                42.0,
                VectorIcon::Calendar,
                None,
                if daily_done { None } else { Some(pulse) },
            ).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.screen = Screen::DailyChallenge;
            }

            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                ui.add_space(16.0);
                let lives_txt = format!("{}/{}", self.progress.effective_lives(), MAX_LIVES);
                if resource_pill(
                    ui,
                    VectorIcon::Heart,
                    Color32::from_rgb(0xFF, 0x4D, 0x79),
                    &lives_txt,
                    Color32::from_rgb(0xD8, 0x32, 0x64),
                    Color32::WHITE,
                ).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.shop_tab = 2;
                    self.show_shop = true;
                }
                ui.add_space(10.0);
                let coins_txt = format_number(self.progress.coins);
                if resource_pill(
                    ui,
                    VectorIcon::Coin,
                    Color32::from_rgb(0xFF, 0xD4, 0x5E),
                    &coins_txt,
                    Color32::from_rgb(0xD8, 0x9B, 0x1F),
                    Color32::from_rgb(0xFF, 0xE0, 0x82),
                ).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.shop_tab = 1;
                    self.show_shop = true;
                }
            });
        });

        let spacer_top = (h * 0.08).clamp(16.0, 56.0);
        ui.add_space(spacer_top);

        // Title "ARROW" (gold) + "AWAY" (white) + Ribbon "ARROW AWAY"
        ui.vertical_centered(|ui| {
            let title_resp = ui.add(
                egui::Label::new(
                    RichText::new("ARROW")
                        .font(FontId::new(46.0, FontFamily::Name("Black".into())))
                        .color(Color32::from_rgb(0xFF, 0xD4, 0x5E)),
                )
                .sense(Sense::click()),
            );
            let title_resp2 = ui.add(
                egui::Label::new(
                    RichText::new("AWAY")
                        .font(FontId::new(46.0, FontFamily::Name("Black".into())))
                        .color(Color32::WHITE),
                )
                .sense(Sense::click()),
            );
            if title_resp.clicked() || title_resp2.clicked() {
                let now = self.start_instant.elapsed().as_secs_f64();
                if now - self.last_title_tap > 2.0 {
                    self.title_taps = 0;
                }
                self.last_title_tap = now;
                self.title_taps += 1;
                if self.title_taps >= 10 {
                    self.title_taps = 0;
                    self.dev_level_input = self.progress.current_level.to_string();
                    self.show_dev_menu = true;
                }
            }

            if self.progress.demo_mode {
                egui::Frame::NONE
                    .fill(Color32::from_rgb(0xE6, 0x7E, 0x22))
                    .corner_radius(CornerRadius::same(8))
                    .inner_margin(egui::Margin::symmetric(10, 2))
                    .show(ui, |ui| {
                        ui.label(RichText::new("DEMO MODE ACTIVE").color(Color32::WHITE).size(11.0));
                    });
            }

            ui.add_space(10.0);
            paint_ribbon_header(
                ui,
                "ARROW AWAY",
                220.0,
                38.0,
                15.0,
                PURPLE_RIB_TOP,
                PURPLE_RIB_BOT,
                PURPLE_RIB_TAIL,
            );
        });

        let spacer_mid = (h * 0.05).clamp(12.0, 38.0);
        ui.add_space(spacer_mid);

        // 4 Stacked Glossy 3D Action Buttons
        let btn_w = (w - 48.0).min(360.0);
        ui.vertical_centered(|ui| {
            if play_now_button(ui, btn_w, self.progress.current_level).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.load_level(self.progress.current_level, None, None);
            }

            ui.add_space(12.0);
            if action_game_button(
                ui,
                btn_w,
                "ALL LEVELS",
                VectorIcon::Grid,
                VectorIcon::Grid,
                Color32::from_rgb(0x9E, 0x54, 0xFF),
                Color32::from_rgb(0x78, 0x25, 0xE6),
                Color32::from_rgb(0x56, 0x15, 0xB3),
                Color32::WHITE,
            ).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.screen = Screen::LevelSelect;
            }

            ui.add_space(10.0);
            if action_game_button(
                ui,
                btn_w,
                "SHOP",
                VectorIcon::Cart,
                VectorIcon::Cart,
                Color32::from_rgb(0xFF, 0xC7, 0x38),
                Color32::from_rgb(0xF0, 0x9B, 0x16),
                Color32::from_rgb(0xB5, 0x6A, 0x00),
                Color32::from_rgb(0x38, 0x20, 0x06),
            ).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.shop_tab = 1;
                self.show_shop = true;
            }

            ui.add_space(10.0);
            if action_game_button(
                ui,
                btn_w,
                "SKIN SHOWCASE",
                VectorIcon::Palette,
                VectorIcon::BowArrow,
                Color32::from_rgb(0x9E, 0x54, 0xFF),
                Color32::from_rgb(0x78, 0x25, 0xE6),
                Color32::from_rgb(0x56, 0x15, 0xB3),
                Color32::WHITE,
            ).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.shop_tab = 0;
                self.show_shop = true;
            }
        });

        // Bottom 4 Circular Purple Icon Buttons
        let rem = (ui.available_height() - 64.0).max(14.0);
        ui.add_space(rem * 0.65);

        let row_w = (w - 72.0).min(280.0);
        ui.vertical_centered(|ui| {
            ui.allocate_ui_with_layout(Vec2::new(row_w, 52.0), Layout::left_to_right(Align::Center), |ui| {
                let gap = ((row_w - 4.0 * 48.0) / 3.0).max(8.0);
                let audio_on = self.progress.sound_enabled || self.progress.music_enabled;
                if purple_circle_button(
                    ui,
                    48.0,
                    if audio_on { VectorIcon::VolumeOn } else { VectorIcon::VolumeOff },
                    None,
                    None,
                ).clicked() {
                    if audio_on {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.progress.sound_enabled = false;
                        self.progress.music_enabled = false;
                        platform::set_music_enabled(false);
                    } else {
                        self.progress.sound_enabled = true;
                        self.progress.music_enabled = true;
                        platform::set_music_enabled(true);
                        platform::play_click();
                    }
                    self.progress.save();
                }
                ui.add_space(gap);
                if purple_circle_button(ui, 48.0, VectorIcon::Vibrate, None, None).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.progress.vibration_enabled = !self.progress.vibration_enabled;
                    self.progress.save();
                    self.toast_msg = Some((
                        if self.progress.vibration_enabled { "Haptics ON".into() } else { "Haptics OFF".into() },
                        1.4,
                    ));
                }
                ui.add_space(gap);
                if purple_circle_button(ui, 48.0, VectorIcon::Help, None, None).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.show_how_to_play = true;
                }
                ui.add_space(gap);
                if purple_circle_button(ui, 48.0, VectorIcon::Settings, None, None).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.show_settings = true;
                }
            });
        });
    }

    // ── Level Select (1:1 match with level_select_screen.dart) ────────────────

    fn ui_level_select(&mut self, ui: &mut Ui) {
        ui.add_space(12.0);
        ui.horizontal(|ui| {
            ui.add_space(16.0);
            if purple_circle_button(ui, 44.0, VectorIcon::Back, None, None).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.screen = Screen::MainMenu;
            }
            ui.add_space(16.0);
            ui.label(
                RichText::new("ALL LEVELS")
                    .font(FontId::new(22.0, FontFamily::Name("Black".into())))
                    .color(GOLD),
            );
        });
        ui.add_space(10.0);

        let avail_w = (ui.available_width() - 32.0).max(200.0);
        let cols = 5usize;
        let spacing = 10.0;
        let cell_w = ((avail_w - spacing * (cols as f32 - 1.0)) / cols as f32).clamp(46.0, 82.0);
        let cell_h = cell_w / 0.85;

        ScrollArea::vertical().show(ui, |ui| {
            ui.add_space(4.0);
            ui.vertical_centered(|ui| {
                egui::Grid::new("all_levels_grid")
                    .spacing(Vec2::splat(spacing))
                    .show(ui, |ui| {
                        for lvl in 1..=500u64 {
                            let unlocked = self.progress.is_level_unlocked(lvl);
                            let stars = self.progress.get_stars(lvl);
                            let ltype = level_type_for(lvl);

                            let (rect, resp) = ui.allocate_exact_size(Vec2::new(cell_w, cell_h), Sense::click());
                            let p = ui.painter();

                            let border = if !unlocked {
                                PURPLE_DARK
                            } else {
                                match ltype {
                                    LevelType::God => RED,
                                    LevelType::Boss => Color32::from_rgb(0x9B, 0x4F, 0xDE),
                                    LevelType::Tutorial => GREEN,
                                    LevelType::Normal => Color32::from_rgba_unmultiplied(0x7B, 0x2F, 0xBE, 130),
                                }
                            };

                            if !unlocked {
                                p.rect_filled(rect, CornerRadius::same(14), Color32::from_rgb(0x1A, 0x0F, 0x3C));
                            } else {
                                let (t, b) = match ltype {
                                    LevelType::God => (Color32::from_rgb(0x6B, 0x10, 0x10), Color32::from_rgb(0x4A, 0x0A, 0x0A)),
                                    LevelType::Boss => (Color32::from_rgb(0x9B, 0x4F, 0xDE), Color32::from_rgb(0x4A, 0x1A, 0x8C)),
                                    _ => (Color32::from_rgb(0x3A, 0x1D, 0x80), Color32::from_rgb(0x2A, 0x12, 0x60)),
                                };
                                paint_rounded_gradient(p, rect, 14.0, t, b);
                            }
                            p.rect_stroke(rect, CornerRadius::same(14), Stroke::new(1.5_f32, border), StrokeKind::Middle);

                            // Type badge icon at top
                            let top_y = rect.top() + 12.0;
                            match ltype {
                                LevelType::God => paint_icon(p, Pos2::new(rect.center().x, top_y), 11.0, VectorIcon::Flame, RED),
                                LevelType::Boss => paint_icon(p, Pos2::new(rect.center().x, top_y), 11.0, VectorIcon::Zap, Color32::from_rgb(0x9B, 0x4F, 0xDE)),
                                LevelType::Tutorial => paint_icon(p, Pos2::new(rect.center().x, top_y), 11.0, VectorIcon::Book, GREEN),
                                LevelType::Normal => {}
                            }

                            if !unlocked {
                                paint_icon(p, rect.center(), 18.0, VectorIcon::Lock, Color32::from_rgb(0x6B, 0x5B, 0x9A));
                            } else {
                                p.text(
                                    rect.center(),
                                    Align2::CENTER_CENTER,
                                    format!("{}", lvl),
                                    FontId::new(if lvl >= 100 { 13.0 } else { 15.5 }, FontFamily::Name("Black".into())),
                                    Color32::WHITE,
                                );
                            }

                            if unlocked && stars > 0 {
                                let sy = rect.bottom() - 10.0;
                                for i in 0..3 {
                                    let sx = rect.center().x + (i as f32 - 1.0) * 10.0;
                                    let filled = (i as u8) < stars;
                                    paint_icon(
                                        p,
                                        Pos2::new(sx, sy),
                                        8.5,
                                        if filled { VectorIcon::Star } else { VectorIcon::StarOutline },
                                        if filled { GOLD } else { Color32::from_rgba_unmultiplied(0x9B, 0x4F, 0xDE, 100) },
                                    );
                                }
                            }

                            if unlocked && resp.clicked() {
                                if self.progress.sound_enabled { platform::play_click(); }
                                self.load_level(lvl, None, None);
                            }

                            if lvl % 5 == 0 {
                                ui.end_row();
                            }
                        }
                    });
            });
            ui.add_space(16.0);
        });
    }

    // ── Daily Challenge (1:1 match with daily_challenge_screen.dart) ──────────

    fn ui_daily_challenge(&mut self, ui: &mut Ui) {
        use chrono::{Datelike, Local, NaiveDate};
        let seeds = self.progress.ensure_daily_month();
        let today = Local::now().date_naive();
        let month_name = match today.month() {
            1 => "January", 2 => "February", 3 => "March", 4 => "April",
            5 => "May", 6 => "June", 7 => "July", 8 => "August",
            9 => "September", 10 => "October", 11 => "November", _ => "December",
        };
        let first_weekday = NaiveDate::from_ymd_opt(today.year(), today.month(), 1)
            .map(|d| d.weekday().num_days_from_sunday() as usize)
            .unwrap_or(0);
        let next_month = if today.month() == 12 {
            NaiveDate::from_ymd_opt(today.year() + 1, 1, 1)
        } else {
            NaiveDate::from_ymd_opt(today.year(), today.month() + 1, 1)
        };
        let day_count = next_month
            .and_then(|d| d.pred_opt())
            .map(|d| d.day())
            .unwrap_or(30);

        ui.add_space(10.0);
        ui.horizontal(|ui| {
            ui.add_space(16.0);
            if purple_circle_button(ui, 42.0, VectorIcon::Back, None, None).clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.screen = Screen::MainMenu;
            }
            ui.add_space(10.0);
            ui.label(
                RichText::new("DAILY CHALLENGE")
                    .font(FontId::new(21.0, FontFamily::Name("Black".into())))
                    .color(GOLD),
            );
        });
        ui.add_space(10.0);

        ScrollArea::vertical().show(ui, |ui| {
            let pad_w = (ui.available_width() - 36.0).max(200.0);
            ui.horizontal(|ui| {
                ui.add_space(18.0);
                ui.vertical(|ui| {
                    ui.set_width(pad_w);

                    // Streak card
                    egui::Frame::NONE
                        .fill(Color32::from_rgba_unmultiplied(0x2A, 0x1A, 0x5E, 210))
                        .stroke(Stroke::new(1.0_f32, SURFACE_LIGHT))
                        .corner_radius(CornerRadius::same(12))
                        .inner_margin(egui::Margin::symmetric(16, 12))
                        .show(ui, |ui| {
                            ui.horizontal(|ui| {
                                let (ic_r, _) = ui.allocate_exact_size(Vec2::splat(28.0), Sense::hover());
                                paint_icon(ui.painter(), ic_r.center(), 26.0, VectorIcon::Flame, Color32::from_rgb(0xFF, 0x8A, 0x45));
                                ui.add_space(8.0);
                                ui.vertical(|ui| {
                                    ui.label(
                                        RichText::new(format!("{} DAY STREAK", self.progress.daily_challenge_streak()))
                                            .font(FontId::new(16.5, FontFamily::Name("Black".into())))
                                            .color(Color32::WHITE),
                                    );
                                    ui.label(
                                        RichText::new(format!("Consecutive completed days in {}", month_name))
                                            .color(Color32::from_rgb(0xCC, 0xBB, 0xEE))
                                            .size(12.0),
                                    );
                                });
                                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                    ui.label(RichText::new(format!("{} {}", month_name, today.year())).color(GOLD).size(12.0));
                                });
                            });
                        });

                    ui.add_space(10.0);

                    // 7-day cycle reward card
                    let reward = self.progress.current_streak_reward();
                    egui::Frame::NONE
                        .fill(Color32::from_rgba_unmultiplied(0x2A, 0x1A, 0x5E, 225))
                        .stroke(Stroke::new(1.0_f32, SURFACE_LIGHT))
                        .corner_radius(CornerRadius::same(12))
                        .inner_margin(egui::Margin::same(14))
                        .show(ui, |ui| {
                            ui.horizontal(|ui| {
                                let (ic_r, _) = ui.allocate_exact_size(Vec2::splat(22.0), Sense::hover());
                                paint_icon(ui.painter(), ic_r.center(), 20.0, VectorIcon::Flame, Color32::from_rgb(0xFF, 0x8A, 0x45));
                                ui.label(
                                    RichText::new(format!("Day {} of 7", self.progress.current_streak_day_in_cycle()))
                                        .font(FontId::new(15.5, FontFamily::Name("Black".into())))
                                        .color(Color32::WHITE),
                                );
                                if !self.progress.has_unclaimed_streak_reward() {
                                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                        ui.label(RichText::new("Claimed today").color(TEXT_MUTED).size(12.0));
                                    });
                                }
                            });
                            ui.add_space(6.0);
                            ui.horizontal(|ui| {
                                if reward[0] > 0 {
                                    let (r, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                                    paint_icon(ui.painter(), r.center(), 15.0, VectorIcon::Coin, GOLD);
                                    ui.label(RichText::new(format!("+{}", reward[0])).color(GOLD).size(13.5));
                                    ui.add_space(10.0);
                                }
                                if reward[1] > 0 {
                                    let (r, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                                    paint_icon(ui.painter(), r.center(), 15.0, VectorIcon::Lightbulb, Color32::from_rgb(0xFF, 0xD4, 0x5E));
                                    ui.label(RichText::new(format!("+{}", reward[1])).color(Color32::from_rgb(0xFF, 0xD4, 0x5E)).size(13.5));
                                    ui.add_space(10.0);
                                }
                                if reward[2] > 0 {
                                    let (r, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                                    paint_icon(ui.painter(), r.center(), 15.0, VectorIcon::Heart, Color32::from_rgb(0xFF, 0x5B, 0x78));
                                    ui.label(RichText::new(format!("+{}", reward[2])).color(Color32::from_rgb(0xFF, 0x5B, 0x78)).size(13.5));
                                }
                            });
                            if self.progress.has_unclaimed_streak_reward() {
                                ui.add_space(8.0);
                                if ui.add(
                                    egui::Button::new(RichText::new("CLAIM").color(Color32::WHITE).size(14.0))
                                        .fill(GREEN)
                                        .corner_radius(CornerRadius::same(16))
                                        .min_size(Vec2::new(ui.available_width(), 38.0)),
                                ).clicked() {
                                    let r = self.progress.claim_streak_reward();
                                    self.toast_msg = Some((format!("Claimed +{} coins!", r[0]), 2.0));
                                }
                            }
                        });

                    ui.add_space(12.0);
                    let spacing = 7.0;
                    let cell_sz = ((pad_w - spacing * 6.0) / 7.0).clamp(34.0, 56.0);
                    egui::Grid::new("daily_cal_grid")
                        .spacing(Vec2::splat(spacing))
                        .show(ui, |ui| {
                            for wd in ["S", "M", "T", "W", "T", "F", "S"] {
                                ui.vertical_centered(|ui| {
                                    ui.label(RichText::new(wd).color(Color32::from_rgb(0xCC, 0xBB, 0xEE)).size(12.5));
                                });
                            }
                            ui.end_row();

                            let total_cells = first_weekday + day_count as usize;
                            for idx in 0..total_cells {
                                if idx < first_weekday {
                                    ui.allocate_exact_size(Vec2::splat(cell_sz), Sense::hover());
                                } else {
                                    let day = (idx - first_weekday + 1) as u32;
                                    let date_key = format!("{:04}-{:02}-{:02}", today.year(), today.month(), day);
                                    let stars = self.progress.daily_challenge_results.get(&date_key).copied().unwrap_or(0);
                                    let is_today = day == today.day();
                                    let is_future = day > today.day();

                                    let (rect, resp) = ui.allocate_exact_size(Vec2::splat(cell_sz), Sense::click());
                                    let p = ui.painter();
                                    let fill = if is_future {
                                        Color32::from_rgb(0x1D, 0x10, 0x42)
                                    } else if stars > 0 {
                                        Color32::from_rgb(0x1F, 0x6F, 0x4A)
                                    } else if is_today {
                                        PURPLE
                                    } else {
                                        SURFACE
                                    };
                                    let border = if is_today {
                                        Color32::from_rgb(0x65, 0xE6, 0xA1)
                                    } else if stars > 0 {
                                        GOLD
                                    } else {
                                        SURFACE_LIGHT
                                    };
                                    p.rect_filled(rect, CornerRadius::same(10), fill);
                                    p.rect_stroke(rect, CornerRadius::same(10), Stroke::new(1.5_f32, border), StrokeKind::Middle);

                                    p.text(
                                        Pos2::new(rect.center().x, rect.center().y - if stars > 0 { 4.0 } else { 0.0 }),
                                        Align2::CENTER_CENTER,
                                        format!("{}", day),
                                        FontId::new(13.5, FontFamily::Name("Black".into())),
                                        if is_future { TEXT_MUTED } else { Color32::WHITE },
                                    );
                                    if stars > 0 {
                                        paint_icon(p, Pos2::new(rect.center().x, rect.bottom() - 9.0), 10.0, VectorIcon::Star, GOLD);
                                    }

                                    if !is_future && resp.clicked() {
                                        if self.progress.sound_enabled { platform::play_click(); }
                                        let seed = seeds.get(&day).copied().unwrap_or(day as u64 * 7919);
                                        self.load_level(480, None, Some((date_key, seed)));
                                    }
                                }
                                if (idx + 1) % 7 == 0 {
                                    ui.end_row();
                                }
                            }
                        });
                });
            });
        });
    }

    // ── Playing Screen (1:1 match with game_screen.dart) ──────────────────────

    fn ui_playing(&mut self, ui: &mut Ui) {
        let Some(s_arc) = self.session.clone() else { return };
        let (lvl_num, grid_size, lives, clear_frac, streak, wrong_flash, mask_bounds) = {
            let s = s_arc.lock().unwrap();
            let n = s.level.grid_size as usize;
            let (mut min_r, mut max_r, mut min_c, mut max_c) = (n as f32, 0.0f32, n as f32, 0.0f32);
            for r in 0..n {
                for c in 0..n {
                    if s.level.mask[r * n + c] {
                        min_r = min_r.min(r as f32);
                        max_r = max_r.max(r as f32);
                        min_c = min_c.min(c as f32);
                        max_c = max_c.max(c as f32);
                    }
                }
            }
            if min_r > max_r {
                min_r = 0.0; max_r = (n - 1) as f32; min_c = 0.0; max_c = (n - 1) as f32;
            }
            (
                s.level.level_number,
                s.level.grid_size,
                s.lives,
                s.clear_fraction(),
                s.visible_streak(),
                s.wrong_flash_timer > 0.0,
                (min_c, max_c, min_r, max_r),
            )
        };

        // Top Bar (72dp): Pause || | LEVEL N + 3 hearts + streak | Hint (badge) + Settings
        let top_h = 72.0;
        let (top_rect, _) = ui.allocate_exact_size(Vec2::new(ui.available_width(), top_h), Sense::hover());
        {
            let mut top_ui = ui.new_child(egui::UiBuilder::new().max_rect(top_rect));
            top_ui.horizontal_centered(|ui| {
                ui.add_space(16.0);
                if purple_circle_button(ui, 44.0, VectorIcon::Pause, None, None).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.show_settings = true;
                }

                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    ui.add_space(16.0);
                    if purple_circle_button(ui, 44.0, VectorIcon::Settings, None, None).clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_settings = true;
                    }
                    ui.add_space(10.0);
                    if purple_circle_button(ui, 44.0, VectorIcon::Lightbulb, Some(self.progress.hints), None).clicked() {
                        self.use_hint();
                    }
                });
            });

            // Center title + 3 hearts + streak
            let p = top_ui.painter();
            let title = if self.is_daily_challenge {
                "DAILY CHALLENGE".to_string()
            } else if self.is_sandbox {
                format!("SANDBOX {}×{}", grid_size, grid_size)
            } else {
                format!("LEVEL {}", lvl_num)
            };
            p.text(
                Pos2::new(top_rect.center().x, top_rect.top() + 20.0),
                Align2::CENTER_CENTER,
                title,
                FontId::new(20.0, FontFamily::Name("Black".into())),
                Color32::WHITE,
            );

            let hy = top_rect.top() + 45.0;
            for i in 0..3 {
                let hx = top_rect.center().x + (i as f32 - 1.0) * 24.0;
                let alive = i < lives;
                paint_icon(
                    p,
                    Pos2::new(hx, hy),
                    18.0,
                    if alive { VectorIcon::Heart } else { VectorIcon::HeartOutline },
                    if alive { Color32::from_rgb(0xFF, 0x33, 0x66) } else { Color32::from_rgb(0x5A, 0x45, 0x7D) },
                );
            }

            if streak >= 2 {
                p.text(
                    Pos2::new(top_rect.center().x, top_rect.top() + 63.0),
                    Align2::CENTER_CENTER,
                    format!("STREAK ×{}", streak),
                    FontId::new(10.5, FontFamily::Name("Black".into())),
                    Color32::from_rgb(0xFF, 0xD4, 0x5E),
                );
            }
        }

        // Optional Timer Pill
        if self.total_time > 0.0 {
            let secs = self.time_remaining.ceil() as i32;
            let low = secs <= 15 || self.time_remaining <= self.total_time * 0.15;
            let tcol = if low { Color32::from_rgb(0xCC, 0x22, 0x00) } else { GOLD };
            ui.vertical_centered(|ui| {
                egui::Frame::NONE
                    .fill(Color32::from_rgba_unmultiplied(0x2A, 0x1A, 0x5E, 210))
                    .stroke(Stroke::new(1.5_f32, if low { tcol } else { SURFACE_LIGHT }))
                    .corner_radius(CornerRadius::same(16))
                    .inner_margin(egui::Margin::symmetric(14, 5))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            let (r, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                            paint_icon(ui.painter(), r.center(), 15.0, VectorIcon::Hourglass, tcol);
                            ui.label(
                                RichText::new(format!("{:02}:{:02}", secs / 60, secs % 60))
                                    .font(FontId::new(14.0, FontFamily::Name("Black".into())))
                                    .color(tcol),
                            );
                        });
                    });
            });
            ui.add_space(6.0);
        }

        // Wavy Progress Bar (matching WavyProgressBar)
        let wave_phase = self.start_instant.elapsed().as_secs_f32().fract();
        ui.vertical_centered(|ui| {
            let bar_w = (ui.available_width() - 32.0).max(120.0);
            wavy_progress_bar(ui, bar_w, 8.0, clear_frac, wave_phase);
        });
        ui.add_space(6.0);

        // Game Board Viewport
        let avail = ui.available_rect_before_wrap();
        let viewport_dp = Rect::from_min_max(avail.min, Pos2::new(avail.max.x, avail.max.y - 4.0));
        let (min_c, max_c, min_r, max_r) = mask_bounds;
        let active_cols = (max_c - min_c + 1.0).max(1.0);
        let active_rows = (max_r - min_r + 1.0).max(1.0);
        let pad = 18.0;
        let base_cell = ((viewport_dp.width() - pad * 2.0) / active_cols)
            .min((viewport_dp.height() - pad * 2.0) / active_rows)
            .max(4.0);
        let cell_dp = base_cell * self.camera_zoom;
        let origin_x_dp = viewport_dp.center().x - ((min_c + max_c + 1.0) * 0.5) * cell_dp + self.camera_pan.x;
        let origin_y_dp = viewport_dp.center().y - ((min_r + max_r + 1.0) * 0.5) * cell_dp + self.camera_pan.y;

        let layout = BoardLayout {
            viewport_dp,
            origin_x_dp,
            origin_y_dp,
            cell_dp,
            min_c,
            max_c,
            min_r,
            max_r,
        };
        self.last_board_layout = Some(layout);

        let resp = ui.allocate_rect(viewport_dp, Sense::click_and_drag());
        #[cfg(not(target_os = "android"))]
        {
            if resp.clicked() {
                if let Some(pos) = resp.interact_pointer_pos() {
                    let gx = (pos.x - layout.origin_x_dp) / layout.cell_dp;
                    let gy = (pos.y - layout.origin_y_dp) / layout.cell_dp;
                    let target = s_arc.lock().ok().and_then(|sess| sess.resolve_arrow_at(gx, gy));
                    if let Some(idx) = target {
                        self.execute_arrow_tap(idx, &layout);
                    }
                }
            }
            if resp.dragged() {
                self.auto_zoom_target = None;
                self.camera_pan += resp.drag_delta();
                self.clamp_pan(&layout);
            }
            let scroll = ui.input(|i| i.smooth_scroll_delta.y);
            if scroll.abs() > 0.5 && resp.hovered() {
                self.auto_zoom_target = None;
                let factor = (1.0 + scroll * 0.0025).clamp(0.85, 1.20);
                self.camera_zoom = (self.camera_zoom * factor).clamp(0.75, 4.0);
                self.clamp_pan(&layout);
            }
        }
        #[cfg(target_os = "android")]
        let _ = resp;

        let ppp = ui.ctx().pixels_per_point();
        let origin_x_px = (origin_x_dp - viewport_dp.left()) * ppp;
        let origin_y_px = (origin_y_dp - viewport_dp.top()) * ppp;
        let cell_px = cell_dp * ppp;
        let vp_w_px = viewport_dp.width() * ppp;
        let vp_h_px = viewport_dp.height() * ppp;
        let time_sec = self.start_instant.elapsed().as_secs_f32();
        let sess_clone = s_arc;
        let renderer_clone = Arc::clone(&self.board_renderer);

        let cb = egui_glow::CallbackFn::new(move |_info, painter| {
            let gl = painter.gl();
            let mut r_guard = renderer_clone.lock().unwrap();
            if r_guard.is_none() {
                match unsafe { BoardRenderer::new(gl) } {
                    Ok(br) => *r_guard = Some(br),
                    Err(e) => {
                        log::error!("BoardRenderer init failed: {}", e);
                        return;
                    }
                }
            }
            if let Some(ref mut br) = *r_guard {
                if let Ok(mut sess) = sess_clone.lock() {
                    unsafe {
                        br.prepare(gl, &mut sess, time_sec);
                        br.draw(gl, origin_x_px, origin_y_px, cell_px, vp_w_px, vp_h_px);
                    }
                }
            }
        });

        ui.painter().add(egui::PaintCallback {
            rect: viewport_dp,
            callback: Arc::new(cb),
        });

        // Top & bottom subtle fade gradients (matching game_screen.dart)
        let fade_h = viewport_dp.height() * 0.08;
        paint_vertical_gradient(
            ui.painter(),
            Rect::from_min_size(viewport_dp.min, Vec2::new(viewport_dp.width(), fade_h)),
            BG_BOTTOM,
            Color32::from_rgba_unmultiplied(0x12, 0x08, 0x30, 80),
            Color32::TRANSPARENT,
        );
        paint_vertical_gradient(
            ui.painter(),
            Rect::from_min_size(Pos2::new(viewport_dp.left(), viewport_dp.bottom() - fade_h), Vec2::new(viewport_dp.width(), fade_h)),
            Color32::TRANSPARENT,
            Color32::from_rgba_unmultiplied(0x12, 0x08, 0x30, 80),
            BG_BOTTOM,
        );

        if wrong_flash {
            ui.painter().rect_filled(
                viewport_dp,
                CornerRadius::ZERO,
                Color32::from_rgba_unmultiplied(255, 38, 56, 65),
            );
        }

        if (self.camera_zoom - 1.0).abs() > 0.08 || self.camera_pan.length() > 16.0 {
            egui::Area::new(egui::Id::new("reset_zoom_btn"))
                .fixed_pos(Pos2::new(viewport_dp.right() - 72.0, viewport_dp.bottom() - 44.0))
                .show(ui.ctx(), |ui| {
                    if ui.add(
                        egui::Button::new(RichText::new("1×").color(Color32::WHITE).size(13.5))
                            .fill(SURFACE_LIGHT)
                            .corner_radius(CornerRadius::same(14))
                            .min_size(Vec2::new(48.0, 32.0)),
                    ).clicked() {
                        self.auto_zoom_target = None;
                        self.camera_zoom = 1.0;
                        self.camera_pan = Vec2::ZERO;
                    }
                });
        }

        if self.inspecting_deadlock {
            egui::Area::new(egui::Id::new("deadlock_resume_btn"))
                .anchor(Align2::CENTER_BOTTOM, Vec2::new(0.0, -24.0))
                .show(ui.ctx(), |ui| {
                    if purple_pill_button(ui, 210.0, 44.0, "DEADLOCK OPTIONS").clicked() {
                        self.inspecting_deadlock = false;
                        self.show_deadlock = true;
                    }
                });
        }
    }

    fn use_hint(&mut self) {
        if self.progress.hints == 0 {
            self.shop_tab = 2;
            self.show_shop = true;
            return;
        }
        let hinted = {
            let Some(ref s_arc) = self.session else { return };
            let Ok(mut s) = s_arc.lock() else { return };
            s.trigger_hint()
        };
        if hinted.is_some() {
            self.progress.hints -= 1;
            self.progress.save();
            if self.progress.sound_enabled { platform::play_click(); }
            self.toast_msg = Some(("A safe arrow is highlighted!".into(), 2.0));
        } else {
            self.toast_msg = Some(("No free arrow — deadlock!".into(), 2.0));
        }
    }

    // ── Modals (1:1 Cream Card + RibbonHeader & Dark Dialogs) ─────────────────

    fn ui_settings_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(ctx, "SETTINGS", 220.0, PURPLE_RIB_TOP, PURPLE_RIB_BOT, PURPLE_RIB_TAIL, |ui| {
            ScrollArea::vertical().max_height(ctx.screen_rect().height() * 0.52).show(ui, |ui| {
                cream_toggle_card(ui, "Sound Effects", &mut self.progress.sound_enabled);
                ui.add_space(8.0);
                if cream_toggle_card(ui, "Music", &mut self.progress.music_enabled) {
                    platform::set_music_enabled(self.progress.music_enabled);
                }
                ui.add_space(8.0);
                cream_toggle_card(ui, "Haptic Feedback", &mut self.progress.vibration_enabled);
                ui.add_space(8.0);
                cream_toggle_card(ui, "Time Limit (Later Levels)", &mut self.progress.time_limit_enabled);
                ui.add_space(8.0);
                cream_toggle_card(ui, "Show Framerate (FPS)", &mut self.progress.show_fps);
                ui.add_space(8.0);

                // Arrow Exit Speed card
                let speeds = ["Slow", "Normal", "Fast"];
                let sel_idx = (self.progress.arrow_speed_index as usize).min(2);
                egui::Frame::NONE
                    .fill(CREAM_INNER)
                    .stroke(Stroke::new(1.5_f32, CREAM_BORDER))
                    .corner_radius(CornerRadius::same(14))
                    .inner_margin(egui::Margin::symmetric(12, 10))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            ui.label(RichText::new("Arrow Exit Speed").color(TEXT_DARK).size(13.5));
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                ui.label(RichText::new(speeds[sel_idx]).color(Color32::from_rgb(0x7E, 0x38, 0xE6)).size(13.0));
                            });
                        });
                        ui.add_space(8.0);
                        ui.horizontal(|ui| {
                            let seg_w = ((ui.available_width() - 12.0) / 3.0).max(50.0);
                            for (i, lbl) in speeds.iter().enumerate() {
                                let is_sel = i == sel_idx;
                                let (r, resp) = ui.allocate_exact_size(Vec2::new(seg_w, 34.0), Sense::click());
                                if is_sel {
                                    paint_rounded_gradient(ui.painter(), r, 10.0, Color32::from_rgb(0x8F, 0x46, 0xE8), Color32::from_rgb(0x6C, 0x28, 0xC7));
                                } else {
                                    ui.painter().rect_filled(r, CornerRadius::same(10), CREAM_INNER);
                                    ui.painter().rect_stroke(r, CornerRadius::same(10), Stroke::new(1.5_f32, CREAM_BORDER), StrokeKind::Middle);
                                }
                                ui.painter().text(
                                    r.center(),
                                    Align2::CENTER_CENTER,
                                    *lbl,
                                    FontId::new(12.5, FontFamily::Proportional),
                                    if is_sel { Color32::WHITE } else { TEXT_DARK },
                                );
                                if resp.clicked() {
                                    if self.progress.sound_enabled { platform::play_click(); }
                                    self.progress.arrow_speed_index = i as u8;
                                    if let Some(ref s_arc) = self.session {
                                        if let Ok(mut s) = s_arc.lock() {
                                            s.arrow_speed_index = i as u8;
                                        }
                                    }
                                    self.progress.save();
                                }
                                if i < 2 { ui.add_space(6.0); }
                            }
                        });
                    });

                ui.add_space(8.0);
                if cream_action_card(ui, VectorIcon::Help, "How to Play").clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.show_settings = false;
                    self.show_how_to_play = true;
                }

                if self.screen == Screen::Playing {
                    ui.add_space(8.0);
                    if cream_action_card(ui, VectorIcon::Refresh, "Restart Level").clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_settings = false;
                        self.show_restart_confirm = true;
                    }
                    ui.add_space(8.0);
                    if cream_action_card(ui, VectorIcon::Home, "Exit to Main Menu").clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_settings = false;
                        self.show_exit_confirm = true;
                    }
                }

                ui.add_space(8.0);
                let (r_rect, r_resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 44.0), Sense::click());
                ui.painter().rect_filled(r_rect, CornerRadius::same(14), Color32::from_rgb(0xFF, 0xF7, 0xF7));
                ui.painter().rect_stroke(r_rect, CornerRadius::same(14), Stroke::new(1.5_f32, Color32::from_rgb(0xFF, 0xD4, 0xD4)), StrokeKind::Middle);
                ui.painter().text(r_rect.center(), Align2::CENTER_CENTER, "Reset Progress", FontId::new(13.5, FontFamily::Name("Black".into())), RED);
                if r_resp.clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.show_settings = false;
                    self.show_reset_confirm = true;
                }
            });

            ui.add_space(12.0);
            if purple_pill_button(ui, ui.available_width(), 48.0, "CLOSE").clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.progress.save();
                self.show_settings = false;
            }
        });
    }

    fn ui_reset_confirm_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(ctx, "RESET PROGRESS?", 220.0, Color32::from_rgb(0xE9, 0x3B, 0x67), Color32::from_rgb(0xBA, 0x1C, 0x43), Color32::from_rgb(0x75, 0x0E, 0x28), |ui| {
            ui.label(RichText::new("This will reset your levels and score back to level 1. Are you sure?").color(TEXT_SUB_DARK).size(13.5));
            ui.add_space(14.0);
            ui.horizontal(|ui| {
                let bw = (ui.available_width() - 10.0) * 0.5;
                if purple_pill_button(ui, bw, 42.0, "CANCEL").clicked() {
                    self.show_reset_confirm = false;
                }
                ui.add_space(10.0);
                if ui.add(
                    egui::Button::new(RichText::new("RESET").color(Color32::WHITE).size(14.0))
                        .fill(RED)
                        .corner_radius(CornerRadius::same(21))
                        .min_size(Vec2::new(bw, 42.0)),
                ).clicked() {
                    self.progress.reset_progress();
                    self.show_reset_confirm = false;
                    self.toast_msg = Some(("Progress reset to Level 1".into(), 2.0));
                }
            });
        });
    }

    fn ui_shop_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(ctx, "SHOP", 220.0, PURPLE_RIB_TOP, PURPLE_RIB_BOT, PURPLE_RIB_TAIL, |ui| {
            // Status Pill (Lives, Coins, Hints)
            egui::Frame::NONE
                .fill(CREAM_INNER)
                .stroke(Stroke::new(1.5_f32, CREAM_BORDER))
                .corner_radius(CornerRadius::same(14))
                .inner_margin(egui::Margin::symmetric(10, 8))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        let (r1, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                        paint_icon(ui.painter(), r1.center(), 14.0, VectorIcon::Heart, Color32::from_rgb(0xFF, 0x4D, 0x79));
                        ui.label(RichText::new(format!("{}/{}", self.progress.effective_lives(), MAX_LIVES)).color(TEXT_DARK).size(13.0));
                        ui.add_space(12.0);
                        let (r2, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                        paint_icon(ui.painter(), r2.center(), 14.0, VectorIcon::Coin, GOLD);
                        ui.label(RichText::new(format_number(self.progress.coins)).color(TEXT_DARK).size(13.0));
                        ui.add_space(12.0);
                        let (r3, _) = ui.allocate_exact_size(Vec2::splat(16.0), Sense::hover());
                        paint_icon(ui.painter(), r3.center(), 14.0, VectorIcon::Lightbulb, Color32::from_rgb(0x7E, 0x38, 0xE6));
                        ui.label(RichText::new(format!("{} Hints", self.progress.hints)).color(TEXT_DARK).size(13.0));
                    });
                });

            ui.add_space(8.0);
            if self.progress.has_unclaimed_daily_coin() {
                egui::Frame::NONE
                    .fill(CREAM_INNER)
                    .stroke(Stroke::new(1.5_f32, CREAM_BORDER))
                    .corner_radius(CornerRadius::same(14))
                    .inner_margin(egui::Margin::symmetric(10, 8))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            let (r, _) = ui.allocate_exact_size(Vec2::splat(20.0), Sense::hover());
                            paint_icon(ui.painter(), r.center(), 18.0, VectorIcon::Coin, GOLD);
                            ui.label(RichText::new("Daily Free Coins").color(TEXT_DARK).size(13.0));
                            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                if ui.add(
                                    egui::Button::new(RichText::new("CLAIM +20").color(Color32::WHITE).size(11.5))
                                        .fill(Color32::from_rgb(0x00, 0xA8, 0x5A))
                                        .corner_radius(CornerRadius::same(10)),
                                ).clicked() {
                                    if self.progress.sound_enabled { platform::play_click(); }
                                    self.progress.claim_daily_coin();
                                    self.toast_msg = Some(("Claimed 20 coins!".into(), 2.0));
                                }
                            });
                        });
                    });
                ui.add_space(8.0);
            }

            // 3 Tabs: SKINS | COINS | HINTS & HEARTS
            ui.horizontal(|ui| {
                let tw = ((ui.available_width() - 12.0) / 3.0).max(60.0);
                for (idx, lbl) in [(0, "SKINS"), (1, "COINS"), (2, "BOOSTS")] {
                    let sel = self.shop_tab == idx;
                    let (r, resp) = ui.allocate_exact_size(Vec2::new(tw, 36.0), Sense::click());
                    if sel {
                        paint_rounded_gradient(ui.painter(), r, 18.0, Color32::from_rgb(0x8F, 0x46, 0xE8), Color32::from_rgb(0x6C, 0x28, 0xC7));
                    } else {
                        ui.painter().rect_filled(r, CornerRadius::same(18), CREAM_INNER);
                        ui.painter().rect_stroke(r, CornerRadius::same(18), Stroke::new(1.5_f32, CREAM_BORDER), StrokeKind::Middle);
                    }
                    ui.painter().text(r.center(), Align2::CENTER_CENTER, lbl, FontId::new(12.0, FontFamily::Name("Black".into())), if sel { Color32::WHITE } else { TEXT_DARK });
                    if resp.clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.shop_tab = idx;
                    }
                    if idx < 2 { ui.add_space(6.0); }
                }
            });

            ui.add_space(10.0);
            ScrollArea::vertical().max_height(ctx.screen_rect().height() * 0.36).show(ui, |ui| {
                match self.shop_tab {
                    0 => {
                        for (id, title, trail, desc, accent) in [
                            ("classic", "Classic", "Trail: Smooth Streak", "Clean, iconic rounded arrows with crisp chevron heads.", Color32::from_rgb(0x8F, 0x46, 0xE8)),
                            ("rainbow", "Rainbow", "Trail: Color Spectrum", "Vibrant spectrum of rainbow colors illuminating every arrow.", Color32::from_rgb(0x00, 0xBF, 0xA5)),
                            ("liquid_neon", "Neon Flow", "Trail: Liquid Halo", "Red neon arrows with white liquid flowing tail to head.", Color32::from_rgb(0xFF, 0x17, 0x44)),
                        ] {
                            let active = self.progress.equipped_skin == id;
                            egui::Frame::NONE
                                .fill(CREAM_INNER)
                                .stroke(Stroke::new(if active { 2.0_f32 } else { 1.5_f32 }, if active { Color32::from_rgb(0x00, 0xBF, 0xA5) } else { CREAM_BORDER }))
                                .corner_radius(CornerRadius::same(16))
                                .inner_margin(egui::Margin::same(10))
                                .show(ui, |ui| {
                                    ui.horizontal(|ui| {
                                        ui.vertical(|ui| {
                                            ui.set_width((ui.available_width() - 92.0).max(110.0));
                                            ui.horizontal(|ui| {
                                                ui.label(RichText::new(title).font(FontId::new(15.0, FontFamily::Name("Black".into()))).color(TEXT_DARK));
                                                if active {
                                                    egui::Frame::NONE
                                                        .fill(Color32::from_rgb(0x00, 0xC8, 0x53))
                                                        .corner_radius(CornerRadius::same(6))
                                                        .inner_margin(egui::Margin::symmetric(6, 2))
                                                        .show(ui, |ui| {
                                                            ui.label(RichText::new("ACTIVE").color(Color32::WHITE).size(9.5));
                                                        });
                                                }
                                            });
                                            ui.label(RichText::new(trail).color(accent).size(11.0));
                                            ui.label(RichText::new(desc).color(TEXT_SUB_DARK).size(10.5));
                                        });
                                        ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                                            let (r, resp) = ui.allocate_exact_size(Vec2::new(82.0, 42.0), Sense::click());
                                            if active {
                                                ui.painter().rect_filled(r, CornerRadius::same(12), Color32::from_rgb(0x82, 0x8A, 0x94));
                                            } else {
                                                paint_rounded_gradient(ui.painter(), r, 12.0, Color32::from_rgb(0x8F, 0x46, 0xE8), Color32::from_rgb(0x6C, 0x28, 0xC7));
                                            }
                                            ui.painter().text(r.center(), Align2::CENTER_CENTER, if active { "EQUIPPED" } else { "EQUIP" }, FontId::new(12.0, FontFamily::Name("Black".into())), Color32::WHITE);
                                            if !active && resp.clicked() {
                                                if self.progress.sound_enabled { platform::play_click(); }
                                                self.progress.equipped_skin = id.to_string();
                                                self.progress.save();
                                                if let Some(ref s_arc) = self.session {
                                                    if let Ok(mut s) = s_arc.lock() {
                                                        s.skin = ArrowSkin::from_str(id);
                                                        s.static_dirty = true;
                                                    }
                                                }
                                            }
                                        });
                                    });
                                });
                            ui.add_space(8.0);
                        }
                    }
                    1 => {
                        ui.label(RichText::new("COINS ARE EARNED BY CLEARING LEVELS").color(TEXT_DARK).size(12.0));
                        ui.add_space(8.0);
                        ui.label(RichText::new("Complete normal, Boss, and God stages to earn coin rewards, or claim your daily bonus above!").color(TEXT_SUB_DARK).size(12.5));
                    }
                    _ => {
                        ui.label(RichText::new("REFILL LIVES & GET HINTS").color(TEXT_DARK).size(12.0));
                        ui.add_space(8.0);
                        if store_item_card(ui, VectorIcon::Heart, Color32::from_rgb(0xFF, 0x4D, 0x79), "Full Lives Refill", "Restore 5 maximum hearts", "250").clicked() {
                            if self.progress.coins >= 250 && self.progress.effective_lives() < MAX_LIVES {
                                self.progress.coins -= 250;
                                self.progress.add_heart(MAX_LIVES);
                            }
                        }
                        ui.add_space(8.0);
                        if store_item_card(ui, VectorIcon::Heart, Color32::from_rgb(0xFF, 0x4D, 0x79), "Single Heart", "Add +1 heart right now", "80").clicked() {
                            if self.progress.coins >= 80 && self.progress.effective_lives() < MAX_LIVES {
                                self.progress.coins -= 80;
                                self.progress.add_heart(1);
                            }
                        }
                        ui.add_space(8.0);
                        if store_item_card(ui, VectorIcon::Lightbulb, Color32::from_rgb(0x7E, 0x38, 0xE6), "Single Hint", "Highlight a safe arrow", "100").clicked() {
                            if self.progress.coins >= 100 {
                                self.progress.coins -= 100;
                                self.progress.hints += 1;
                                self.progress.save();
                            }
                        }
                        ui.add_space(8.0);
                        if store_item_card(ui, VectorIcon::Lightbulb, Color32::from_rgb(0x7E, 0x38, 0xE6), "3 Hints Pack", "Best value hint bundle", "250").clicked() {
                            if self.progress.coins >= 250 {
                                self.progress.coins -= 250;
                                self.progress.hints += 3;
                                self.progress.save();
                            }
                        }
                    }
                }
            });

            ui.add_space(12.0);
            if purple_pill_button(ui, ui.available_width(), 48.0, "CLOSE").clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.show_shop = false;
            }
        });
    }

    fn ui_how_to_play_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(ctx, "HOW TO PLAY", 220.0, PURPLE_RIB_TOP, PURPLE_RIB_BOT, PURPLE_RIB_TAIL, |ui| {
            ui.vertical_centered(|ui| {
                ui.label(RichText::new("Master the arrows & mechanics").color(TEXT_SUB_DARK).size(12.5));
            });
            ui.add_space(10.0);

            how_to_card(ui, Color32::from_rgb(0xE8, 0xD7, 0xFF), VectorIcon::NavArrow, Color32::from_rgb(0x7E, 0x38, 0xE6), "Tap Clear Arrows", "Arrows fly straight in the direction they point. Tap an arrow only when its path is unblocked!");
            ui.add_space(8.0);
            how_to_card(ui, Color32::from_rgb(0xFF, 0xE0, 0xE0), VectorIcon::Shield, RED, "3 In-Level Shields", "Tapping a blocked arrow costs 1 shield. Clear the board before running out!");
            ui.add_space(8.0);
            how_to_card(ui, Color32::from_rgb(0xFF, 0xDE, 0xE6), VectorIcon::Heart, Color32::from_rgb(0xFF, 0x4D, 0x79), "Universal Hearts", "5 Max Hearts regenerate every 10 minutes. Long-press any arrow to preview its exit path!");
            ui.add_space(8.0);
            how_to_card(ui, Color32::from_rgb(0xFF, 0xF0, 0xC7), VectorIcon::Star, GOLD, "Coins & Rewards", "Earn coins by completing levels to refill hearts or buy hints in the Shop!");

            ui.add_space(14.0);
            if purple_pill_button(ui, ui.available_width(), 48.0, "GOT IT, LET'S PLAY!").clicked() {
                if self.progress.sound_enabled { platform::play_click(); }
                self.show_how_to_play = false;
            }
        });
    }

    fn ui_dev_menu_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(ctx, "DEV MENU", 210.0, PURPLE_RIB_TOP, PURPLE_RIB_BOT, PURPLE_RIB_TAIL, |ui| {
            if !self.dev_unlocked {
                ui.label(RichText::new(format!("PIN: {}", "*".repeat(self.dev_key_input.len()))).color(TEXT_DARK).size(16.0));
                ui.add_space(6.0);
                egui::Grid::new("dev_pin_pad").spacing(Vec2::splat(6.0)).show(ui, |ui| {
                    for d in 1..=9 {
                        if ui.add(egui::Button::new(format!("{}", d)).min_size(Vec2::new(72.0, 36.0))).clicked() {
                            self.dev_key_input.push_str(&d.to_string());
                        }
                        if d % 3 == 0 { ui.end_row(); }
                    }
                    if ui.add(egui::Button::new("CLR").min_size(Vec2::new(72.0, 36.0))).clicked() {
                        self.dev_key_input.clear();
                    }
                    if ui.add(egui::Button::new("0").min_size(Vec2::new(72.0, 36.0))).clicked() {
                        self.dev_key_input.push('0');
                    }
                    if ui.add(egui::Button::new("OK").fill(GREEN_DARK).min_size(Vec2::new(72.0, 36.0))).clicked() {
                        if self.dev_key_input.trim() == "764462" {
                            self.dev_unlocked = true;
                        } else {
                            self.dev_key_input.clear();
                        }
                    }
                    ui.end_row();
                });
            } else {
                ui.horizontal(|ui| {
                    if ui.button("+1000 Coins").clicked() {
                        self.progress.coins += 1000;
                        self.progress.save();
                    }
                    if ui.button("+10 Hints").clicked() {
                        self.progress.hints += 10;
                        self.progress.save();
                    }
                    if ui.button(if self.progress.demo_mode { "Demo: ON" } else { "Demo: OFF" }).clicked() {
                        self.progress.demo_mode = !self.progress.demo_mode;
                    }
                });
                ui.add_space(8.0);
                ui.label(RichText::new("Quick Jump Level:").color(TEXT_DARK).size(13.0));
                ui.horizontal(|ui| {
                    for lvl in [10u64, 50, 200, 350, 500] {
                        if ui.add(egui::Button::new(format!("L{}", lvl)).min_size(Vec2::new(48.0, 32.0))).clicked() {
                            self.show_dev_menu = false;
                            self.load_level(lvl, None, None);
                        }
                    }
                });
                ui.add_space(6.0);
                ui.add(egui::Slider::new(&mut self.dev_sandbox_grid, 10..=40).text("Sandbox Grid"));
                if ui.button("GENERATE SANDBOX").clicked() {
                    let gs = self.dev_sandbox_grid;
                    self.show_dev_menu = false;
                    self.load_level(250, Some(gs), None);
                }
            }
            ui.add_space(10.0);
            if purple_pill_button(ui, ui.available_width(), 44.0, "CLOSE").clicked() {
                self.show_dev_menu = false;
            }
        });
    }

    fn ui_restart_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(
            ctx,
            "RESTART",
            210.0,
            Color32::from_rgb(0xFF, 0x7A, 0x45),
            Color32::from_rgb(0xE6, 0x51, 0x00),
            Color32::from_rgb(0x8C, 0x32, 0x00),
            |ui| {
                ui.vertical_centered(|ui| {
                    ui.label(RichText::new("Restart Level?").font(FontId::new(18.0, FontFamily::Name("Black".into()))).color(TEXT_DARK));
                    ui.add_space(6.0);
                    ui.label(RichText::new("Are you sure you want to restart this level?\nIn-level progress will be lost.").color(TEXT_SUB_DARK).size(12.5));
                });
                ui.add_space(16.0);
                ui.horizontal(|ui| {
                    let bw = (ui.available_width() - 12.0) * 0.5;
                    if purple_pill_button(ui, bw, 46.0, "CANCEL").clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_restart_confirm = false;
                    }
                    ui.add_space(12.0);
                    let (r, resp) = ui.allocate_exact_size(Vec2::new(bw, 46.0), Sense::click());
                    paint_rounded_gradient(ui.painter(), r, 16.0, Color32::from_rgb(0xFF, 0x4D, 0x79), Color32::from_rgb(0xE0, 0x24, 0x5E));
                    ui.painter().text(r.center(), Align2::CENTER_CENTER, "RESTART", FontId::new(15.0, FontFamily::Name("Black".into())), Color32::WHITE);
                    if resp.clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_restart_confirm = false;
                        if let Some(ref s_arc) = self.session {
                            if let Ok(mut s) = s_arc.lock() {
                                s.reset();
                            }
                        }
                    }
                });
            },
        );
    }

    fn ui_exit_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(
            ctx,
            "EXIT LEVEL",
            210.0,
            Color32::from_rgb(0xE9, 0x3B, 0x67),
            Color32::from_rgb(0xBA, 0x1C, 0x43),
            Color32::from_rgb(0x75, 0x0E, 0x28),
            |ui| {
                ui.vertical_centered(|ui| {
                    ui.label(RichText::new("Exit to Main Menu?").font(FontId::new(18.0, FontFamily::Name("Black".into()))).color(TEXT_DARK));
                    ui.add_space(6.0);
                    ui.label(RichText::new("Are you sure you want to return to the main menu?\nIn-level progress will be lost.").color(TEXT_SUB_DARK).size(12.5));
                });
                ui.add_space(16.0);
                ui.horizontal(|ui| {
                    let bw = (ui.available_width() - 12.0) * 0.5;
                    if purple_pill_button(ui, bw, 46.0, "STAY").clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_exit_confirm = false;
                    }
                    ui.add_space(12.0);
                    let (r, resp) = ui.allocate_exact_size(Vec2::new(bw, 46.0), Sense::click());
                    paint_rounded_gradient(ui.painter(), r, 16.0, Color32::from_rgb(0xFF, 0x33, 0x66), Color32::from_rgb(0xD6, 0x18, 0x48));
                    ui.painter().text(r.center(), Align2::CENTER_CENTER, "EXIT", FontId::new(15.0, FontFamily::Name("Black".into())), Color32::WHITE);
                    if resp.clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        self.show_exit_confirm = false;
                        self.progress.consume_heart();
                        self.session = None;
                        self.screen = Screen::MainMenu;
                    }
                });
            },
        );
    }

    fn ui_complete_modal(&mut self, ctx: &egui::Context) {
        dark_modal_card(ctx, "level_complete", |ui| {
            ui.vertical_centered(|ui| {
                let (ir, _) = ui.allocate_exact_size(Vec2::splat(48.0), Sense::hover());
                paint_icon(ui.painter(), ir.center(), 42.0, VectorIcon::Party, PURPLE);
                ui.add_space(8.0);
                ui.label(RichText::new("Level Complete!").font(FontId::new(25.0, FontFamily::Name("Black".into()))).color(Color32::WHITE));
                ui.add_space(12.0);

                // 3 Stars
                let (sr, _) = ui.allocate_exact_size(Vec2::new(140.0, 38.0), Sense::hover());
                for i in 0..3 {
                    let sx = sr.center().x + (i as f32 - 1.0) * 44.0;
                    let earned = (i as u8) < self.complete_stars;
                    paint_icon(
                        ui.painter(),
                        Pos2::new(sx, sr.center().y),
                        34.0,
                        if earned { VectorIcon::Star } else { VectorIcon::StarOutline },
                        if earned { Color32::from_rgb(0xE2, 0xB9, 0x3C) } else { SURFACE_LIGHT },
                    );
                }

                ui.add_space(14.0);
                egui::Frame::NONE
                    .fill(Color32::from_rgba_unmultiplied(0xF5, 0xA6, 0x23, 28))
                    .stroke(Stroke::new(1.2_f32, Color32::from_rgba_unmultiplied(0xF5, 0xA6, 0x23, 85)))
                    .corner_radius(CornerRadius::same(14))
                    .inner_margin(egui::Margin::symmetric(22, 10))
                    .show(ui, |ui| {
                        ui.horizontal(|ui| {
                            let (cr, _) = ui.allocate_exact_size(Vec2::splat(22.0), Sense::hover());
                            paint_icon(ui.painter(), cr.center(), 20.0, VectorIcon::Coin, Color32::from_rgb(0xE2, 0xB9, 0x3C));
                            ui.label(RichText::new(format!("+{}", self.complete_reward)).font(FontId::new(21.0, FontFamily::Name("Black".into()))).color(GOLD));
                        });
                    });

                ui.add_space(8.0);
                let streak_txt = if self.complete_max_streak > 0 {
                    format!("MAX TAP STREAK  ×{}", self.complete_max_streak)
                } else {
                    "NO TAP STREAK THIS LEVEL".to_string()
                };
                ui.label(RichText::new(streak_txt).color(GOLD).size(12.5));
                ui.add_space(18.0);

                let next_lvl = self.session.as_ref().and_then(|s| s.lock().ok()).map(|s| s.level.level_number + 1).unwrap_or(2);
                if !self.is_daily_challenge && next_lvl <= 500 {
                    if purple_pill_button(ui, ui.available_width(), 48.0, "Next Level").clicked() {
                        if self.progress.sound_enabled { platform::play_click(); }
                        let sb = if self.is_sandbox { Some(self.sandbox_grid_size) } else { None };
                        self.load_level(next_lvl, sb, None);
                    }
                    ui.add_space(8.0);
                }

                if ui.add(egui::Button::new(RichText::new("Back to Menu").color(Color32::from_rgb(0xCC, 0xBB, 0xEE)).size(14.0)).frame(false)).clicked() {
                    if self.progress.sound_enabled { platform::play_click(); }
                    self.show_complete = false;
                    self.session = None;
                    self.screen = Screen::MainMenu;
                }
            });
        });
    }

    fn ui_game_over_modal(&mut self, ctx: &egui::Context) {
        dark_modal_card(ctx, "game_over", |ui| {
            ui.vertical_centered(|ui| {
                let (ir, _) = ui.allocate_exact_size(Vec2::splat(48.0), Sense::hover());
                paint_icon(
                    ui.painter(),
                    ir.center(),
                    42.0,
                    if self.game_over_timeout { VectorIcon::Hourglass } else { VectorIcon::HeartOutline },
                    GOLD,
                );
                ui.add_space(10.0);
                let title = if self.game_over_timeout { "Out of Time!" } else { "Out of Lives!" };
                ui.label(RichText::new(title).font(FontId::new(25.0, FontFamily::Name("Black".into()))).color(Color32::WHITE));
                ui.add_space(16.0);

                if self.progress.coins >= 80 {
                    let (r, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 46.0), Sense::click());
                    paint_rounded_gradient(ui.painter(), r, 16.0, GREEN, GREEN_DARK);
                    ui.painter().text(r.center(), Align2::CENTER_CENTER, "Continue (+1 Heart • 80 Coins)", FontId::new(14.0, FontFamily::Name("Black".into())), Color32::WHITE);
                    if resp.clicked() {
                        self.progress.coins -= 80;
                        self.progress.save();
                        if let Some(ref s_arc) = self.session {
                            if let Ok(mut s) = s_arc.lock() {
                                s.lives = 1;
                                s.is_game_over = false;
                            }
                        }
                        if self.game_over_timeout {
                            self.time_remaining = 45.0;
                        }
                        self.show_game_over = false;
                    }
                    ui.add_space(10.0);
                }

                if purple_pill_button(ui, ui.available_width(), 46.0, "Restart Level").clicked() {
                    let lvl = self.session.as_ref().and_then(|s| s.lock().ok()).map(|s| s.level.level_number).unwrap_or(1);
                    let sb = if self.is_sandbox { Some(self.sandbox_grid_size) } else { None };
                    let daily = self.daily_date_key.clone().map(|k| (k, 7919));
                    self.load_level(lvl, sb, daily);
                }
                ui.add_space(8.0);
                if ui.add(egui::Button::new(RichText::new("Back to Menu").color(Color32::from_rgb(0xCC, 0xBB, 0xEE)).size(14.0)).frame(false)).clicked() {
                    self.show_game_over = false;
                    self.session = None;
                    self.screen = Screen::MainMenu;
                }
            });
        });
    }

    fn ui_deadlock_modal(&mut self, ctx: &egui::Context) {
        dark_modal_card(ctx, "deadlock", |ui| {
            ui.vertical_centered(|ui| {
                ui.label(RichText::new("Deadlock!").font(FontId::new(24.0, FontFamily::Name("Black".into()))).color(Color32::WHITE));
                ui.add_space(8.0);
                ui.label(RichText::new("No remaining arrows can exit the board.").color(Color32::from_rgb(0xCC, 0xBB, 0xEE)).size(13.5));
                ui.add_space(16.0);
                if purple_pill_button(ui, ui.available_width(), 46.0, "Restart Level").clicked() {
                    self.show_deadlock = false;
                    if let Some(ref s_arc) = self.session {
                        if let Ok(mut s) = s_arc.lock() {
                            s.reset();
                        }
                    }
                }
                ui.add_space(10.0);
                ui.horizontal(|ui| {
                    if ui.button("Inspect Board").clicked() {
                        self.show_deadlock = false;
                        self.inspecting_deadlock = true;
                    }
                    if ui.button("Main Menu").clicked() {
                        self.show_deadlock = false;
                        self.session = None;
                        self.screen = Screen::MainMenu;
                    }
                });
            });
        });
    }

    fn ui_heart_required_modal(&mut self, ctx: &egui::Context) {
        cream_ribbon_modal(ctx, "NO HEARTS", 200.0, Color32::from_rgb(0xE9, 0x3B, 0x67), Color32::from_rgb(0xBA, 0x1C, 0x43), Color32::from_rgb(0x75, 0x0E, 0x28), |ui| {
            let wait_txt = match self.progress.secs_until_next_heart() {
                Some(s) => format!("Next heart in {}:{:02}", s / 60, s % 60),
                None => "Refill hearts in the Shop to keep playing!".into(),
            };
            ui.label(RichText::new(wait_txt).color(TEXT_DARK).size(14.0));
            ui.add_space(12.0);
            if self.progress.coins >= 80 {
                let (r, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 44.0), Sense::click());
                paint_rounded_gradient(ui.painter(), r, 16.0, Color32::from_rgb(0xFF, 0xC7, 0x38), Color32::from_rgb(0xF0, 0x9B, 0x16));
                ui.painter().text(r.center(), Align2::CENTER_CENTER, "BUY 1 HEART (80 Coins)", FontId::new(14.0, FontFamily::Name("Black".into())), Color32::from_rgb(0x38, 0x20, 0x06));
                if resp.clicked() {
                    self.progress.coins -= 80;
                    self.progress.add_heart(1);
                    self.show_heart_dialog = false;
                }
                ui.add_space(8.0);
            }
            if purple_pill_button(ui, ui.available_width(), 42.0, "CLOSE").clicked() {
                self.show_heart_dialog = false;
            }
        });
    }
}

fn format_number(n: u32) -> String {
    let s = n.to_string();
    let mut out = String::with_capacity(s.len() + 2);
    for (i, ch) in s.chars().rev().enumerate() {
        if i > 0 && i % 3 == 0 {
            out.push(',');
        }
        out.push(ch);
    }
    out.chars().rev().collect()
}

fn cream_toggle_card(ui: &mut Ui, label: &str, val: &mut bool) -> bool {
    let mut changed = false;
    egui::Frame::NONE
        .fill(CREAM_INNER)
        .stroke(Stroke::new(1.5_f32, CREAM_BORDER))
        .corner_radius(CornerRadius::same(14))
        .inner_margin(egui::Margin::symmetric(12, 10))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                ui.label(RichText::new(label).color(TEXT_DARK).size(13.5));
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    changed = purple_switch(ui, val);
                });
            });
        });
    changed
}

fn cream_action_card(ui: &mut Ui, icon: VectorIcon, label: &str) -> egui::Response {
    let (rect, resp) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 48.0), Sense::click());
    let p = ui.painter();
    p.rect_filled(rect, CornerRadius::same(14), CREAM_INNER);
    p.rect_stroke(rect, CornerRadius::same(14), Stroke::new(1.5_f32, CREAM_BORDER), StrokeKind::Middle);
    let ic = Pos2::new(rect.left() + 28.0, rect.center().y);
    p.circle_filled(ic, 16.0, Color32::from_rgb(0xE8, 0xD7, 0xFF));
    paint_icon(p, ic, 17.0, icon, Color32::from_rgb(0x7E, 0x38, 0xE6));
    p.text(Pos2::new(rect.left() + 56.0, rect.center().y), Align2::LEFT_CENTER, label, FontId::new(14.0, FontFamily::Proportional), TEXT_DARK);
    resp
}

fn how_to_card(ui: &mut Ui, bg: Color32, icon: VectorIcon, icon_col: Color32, title: &str, desc: &str) {
    egui::Frame::NONE
        .fill(CREAM_INNER)
        .stroke(Stroke::new(1.5_f32, CREAM_BORDER))
        .corner_radius(CornerRadius::same(14))
        .inner_margin(egui::Margin::symmetric(10, 8))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                let (r, _) = ui.allocate_exact_size(Vec2::splat(36.0), Sense::hover());
                ui.painter().circle_filled(r.center(), 18.0, bg);
                paint_icon(ui.painter(), r.center(), 19.0, icon, icon_col);
                ui.add_space(8.0);
                ui.vertical(|ui| {
                    ui.label(RichText::new(title).font(FontId::new(13.5, FontFamily::Name("Black".into()))).color(TEXT_DARK));
                    ui.label(RichText::new(desc).color(TEXT_SUB_DARK).size(11.0));
                });
            });
        });
}

fn store_item_card(ui: &mut Ui, icon: VectorIcon, icon_col: Color32, title: &str, subtitle: &str, cost: &str) -> egui::Response {
    let mut clicked_resp = None;
    egui::Frame::NONE
        .fill(CREAM_INNER)
        .stroke(Stroke::new(1.5_f32, CREAM_BORDER))
        .corner_radius(CornerRadius::same(14))
        .inner_margin(egui::Margin::symmetric(10, 8))
        .show(ui, |ui| {
            ui.horizontal(|ui| {
                let (ir, _) = ui.allocate_exact_size(Vec2::splat(34.0), Sense::hover());
                paint_icon(ui.painter(), ir.center(), 24.0, icon, icon_col);
                ui.add_space(6.0);
                ui.vertical(|ui| {
                    ui.label(RichText::new(title).font(FontId::new(14.0, FontFamily::Name("Black".into()))).color(TEXT_DARK));
                    ui.label(RichText::new(subtitle).color(TEXT_SUB_DARK).size(11.0));
                });
                ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                    let (br, resp) = ui.allocate_exact_size(Vec2::new(72.0, 34.0), Sense::click());
                    ui.painter().rect_filled(br, CornerRadius::same(10), icon_col);
                    ui.painter().text(br.center(), Align2::CENTER_CENTER, format!("{} $", cost), FontId::new(12.5, FontFamily::Name("Black".into())), Color32::WHITE);
                    clicked_resp = Some(resp);
                });
            });
        });
    clicked_resp.unwrap()
}

fn dark_modal_card(ctx: &egui::Context, id: &str, add_contents: impl FnOnce(&mut Ui)) {
    egui::Area::new(egui::Id::new("dark_modal_backdrop"))
        .fixed_pos(Pos2::ZERO)
        .show(ctx, |ui| {
            ui.painter().rect_filled(ctx.screen_rect(), CornerRadius::ZERO, Color32::from_rgba_unmultiplied(0, 0, 0, 200));
        });
    let max_w = (ctx.screen_rect().width() - 48.0).min(340.0);
    egui::Window::new(id)
        .title_bar(false)
        .collapsible(false)
        .resizable(false)
        .anchor(Align2::CENTER_CENTER, Vec2::ZERO)
        .fixed_size(Vec2::new(max_w, 0.0))
        .frame(
            egui::Frame::NONE
                .fill(BG_BOTTOM)
                .stroke(Stroke::new(3.0_f32, SURFACE_LIGHT))
                .corner_radius(CornerRadius::same(28))
                .inner_margin(egui::Margin::same(24)),
        )
        .show(ctx, |ui| {
            add_contents(ui);
        });
}
