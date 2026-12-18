use crate::model::{
    ArrowDirection, ArrowSpec, LevelData, OrphanDotType, SnakeMechanic,
    MAX_GAMEPLAY_LIVES,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ArrowSkin {
    Classic,
    Rainbow,
    LiquidNeon,
    CyberCyan,
    RoyalGold,
    EmeraldVenom,
    PastelPop,
}

impl ArrowSkin {
    pub fn from_str(s: &str) -> Self {
        match s {
            "rainbow" => Self::Rainbow,
            "liquid_neon" => Self::LiquidNeon,
            "cyber_cyan" => Self::CyberCyan,
            "royal_gold" => Self::RoyalGold,
            "emerald_venom" => Self::EmeraldVenom,
            "pastel_pop" => Self::PastelPop,
            _ => Self::Classic,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Classic => "classic",
            Self::Rainbow => "rainbow",
            Self::LiquidNeon => "liquid_neon",
            Self::CyberCyan => "cyber_cyan",
            Self::RoyalGold => "royal_gold",
            Self::EmeraldVenom => "emerald_venom",
            Self::PastelPop => "pastel_pop",
        }
    }

    #[inline]
    pub fn has_flow(self) -> bool {
        matches!(self, Self::LiquidNeon | Self::CyberCyan | Self::EmeraldVenom)
    }
}

#[derive(Debug, Clone)]
pub enum ArrowAnim {
    Idle,
    Exiting {
        progress: f32,
        duration: f32,
        track: Vec<(f32, f32)>, // grid-cell space (col+0.5, row+0.5)
        dist: Vec<f32>,
        head_dist: f32,
        tail_dist: f32,
        pop_thresholds: Vec<f32>,
        pop_cells: Vec<(u8, u8)>,
        pop_cursor: usize,
        consumed_dots: Vec<(u8, u8, OrphanDotType, f32)>, // (row, col, type, track_dist)
    },
    Blocked {
        time: f32,
        duration: f32,
        max_slide: f32,
        track: Vec<(f32, f32)>,
        dist: Vec<f32>,
        head_dist: f32,
        tail_dist: f32,
    },
    LockedRattle {
        time: f32,
    },
    Gone,
}

#[derive(Debug, Clone)]
pub struct ArrowRuntime {
    pub id: usize,
    pub spec: ArrowSpec,
    pub anim: ArrowAnim,
    pub hint_timer: f32,
    pub liquid_segs: Vec<(f32, f32)>, // (start_frac, len_frac)
}

#[derive(Debug, Clone, Copy)]
pub struct PopCell {
    pub row: u8,
    pub col: u8,
    pub elapsed: f32,
}

#[derive(Debug, Clone)]
pub struct CollisionHighlight {
    pub hit_x: f32,
    pub hit_y: f32,
    pub source_arrows: Vec<usize>,
    pub blocker_arrows: Vec<usize>,
    pub timer: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TapOutcome {
    Exited,
    Blocked,
    Ignored,
}

#[derive(Debug, Clone, Copy)]
pub struct GameEvents {
    pub exited: bool,
    pub blocked: bool,
    pub life_lost: bool,
    pub completed: bool,
    pub game_over: bool,
    pub deadlocked: bool,
    pub collision_focus: Option<(f32, f32)>,
}

impl Default for GameEvents {
    fn default() -> Self {
        Self {
            exited: false,
            blocked: false,
            life_lost: false,
            completed: false,
            game_over: false,
            deadlocked: false,
            collision_focus: None,
        }
    }
}

pub struct GameSession {
    pub level: LevelData,
    pub arrows: Vec<ArrowRuntime>,
    /// Flat `grid_size * grid_size`: index of idle/blocked arrow occupying cell, or -1 if empty/exiting.
    pub cell_owner: Vec<i32>,
    /// Flat `grid_size * grid_size`: active orphan dot at cell.
    pub active_dots: Vec<Option<OrphanDotType>>,
    /// Distinct arrow-body cells cleared so far for the progress bar.
    cleared_dot_cells: Vec<bool>,
    pub total_arrow_dots: usize,
    pub cleared_arrow_dots_count: usize,

    pub popping_cells: Vec<PopCell>,
    pub preview_arrow: Option<(usize, Vec<(f32, f32)>, bool)>, // (arrow_idx, grid-space pts, is_blocked)
    pub last_collision: Option<CollisionHighlight>,

    pub lives: i32,
    pub moves_used: u32,
    pub lives_lost: u32,
    pub tap_streak: u32,
    pub max_tap_streak: u32,
    pub streak_timer: f32,

    pub is_complete: bool,
    pub is_game_over: bool,
    pub is_deadlocked: bool,

    pub skin: ArrowSkin,
    pub arrow_speed_index: u8, // 0=Slow, 1=Normal, 2=Fast
    pub flow_phase: f32,
    pub wrong_flash_timer: f32,
    pub static_dirty: bool,
}

impl GameSession {
    pub fn new(level: LevelData, skin: ArrowSkin, arrow_speed_index: u8) -> Self {
        let n = level.grid_size as usize;
        let mut cell_owner = vec![-1i32; n * n];
        let mut total_arrow_dots = 0usize;

        let mut arrows = Vec::with_capacity(level.arrows.len());
        for (idx, spec) in level.arrows.iter().enumerate() {
            for &(r, c) in &spec.path {
                let cell = r as usize * n + c as usize;
                if cell < cell_owner.len() {
                    cell_owner[cell] = idx as i32;
                }
                total_arrow_dots += 1;
            }
            let segs = build_liquid_segs(idx, spec.path.len());
            arrows.push(ArrowRuntime {
                id: idx,
                spec: spec.clone(),
                anim: ArrowAnim::Idle,
                hint_timer: 0.0,
                liquid_segs: segs,
            });
        }

        let mut active_dots = vec![None; n * n];
        for d in &level.orphan_dots {
            let cell = d.row as usize * n + d.col as usize;
            if cell < active_dots.len() {
                active_dots[cell] = Some(d.dot_type);
            }
        }

        Self {
            level,
            arrows,
            cell_owner,
            active_dots,
            cleared_dot_cells: vec![false; n * n],
            total_arrow_dots,
            cleared_arrow_dots_count: 0,
            popping_cells: Vec::new(),
            preview_arrow: None,
            last_collision: None,
            lives: MAX_GAMEPLAY_LIVES,
            moves_used: 0,
            lives_lost: 0,
            tap_streak: 0,
            max_tap_streak: 0,
            streak_timer: 0.0,
            is_complete: false,
            is_game_over: false,
            is_deadlocked: false,
            skin,
            arrow_speed_index,
            flow_phase: 0.0,
            wrong_flash_timer: 0.0,
            static_dirty: true,
        }
    }

    pub fn reset(&mut self) {
        let level = self.level.clone();
        *self = Self::new(level, self.skin, self.arrow_speed_index);
    }

    pub fn remaining_arrows(&self) -> usize {
        self.arrows
            .iter()
            .filter(|a| !matches!(a.anim, ArrowAnim::Gone))
            .count()
    }

    pub fn visible_streak(&self) -> u32 {
        if self.tap_streak >= 2 && self.streak_timer > 0.0 {
            self.tap_streak
        } else {
            0
        }
    }

    pub fn clear_fraction(&self) -> f32 {
        if self.total_arrow_dots == 0 {
            1.0
        } else {
            (self.cleared_arrow_dots_count as f32 / self.total_arrow_dots as f32).clamp(0.0, 1.0)
        }
    }

    pub fn has_active_animations(&self) -> bool {
        if !self.popping_cells.is_empty()
            || self.wrong_flash_timer > 0.0
            || self.last_collision.is_some()
        {
            return true;
        }
        self.arrows.iter().any(|a| {
            a.hint_timer > 0.0 || !matches!(a.anim, ArrowAnim::Idle | ArrowAnim::Gone)
        })
    }

    /// O(1) spatial hit resolution in grid-cell coordinates (fx, fy in [0, grid_size]).
    /// Never clips left/top/right/bottom edges and checks neighboring cells within reach.
    pub fn resolve_arrow_at(&self, gx: f32, gy: f32) -> Option<usize> {
        let n = self.level.grid_size as i32;
        let reach = 0.42f32;
        let reach_sq = reach * reach;

        let c_center = gx.floor() as i32;
        let r_center = gy.floor() as i32;

        let mut best_idx: Option<usize> = None;
        let mut best_d_sq = f32::INFINITY;
        let mut best_c_sq = f32::INFINITY;

        for dr in -1..=1 {
            let r = r_center + dr;
            if r < 0 || r >= n {
                continue;
            }
            for dc in -1..=1 {
                let c = c_center + dc;
                if c < 0 || c >= n {
                    continue;
                }
                let owner = self.cell_owner[r as usize * n as usize + c as usize];
                if owner < 0 {
                    continue;
                }
                let idx = owner as usize;
                if matches!(self.arrows[idx].anim, ArrowAnim::Exiting { .. } | ArrowAnim::Gone) {
                    continue;
                }

                let left = c as f32;
                let right = left + 1.0;
                let top = r as f32;
                let bottom = top + 1.0;

                let dx = if gx < left {
                    left - gx
                } else if gx > right {
                    gx - right
                } else {
                    0.0
                };
                let dy = if gy < top {
                    top - gy
                } else if gy > bottom {
                    gy - bottom
                } else {
                    0.0
                };
                let d_sq = dx * dx + dy * dy;
                if d_sq > reach_sq {
                    continue;
                }

                let cx = left + 0.5;
                let cy = top + 0.5;
                let c_sq = (gx - cx) * (gx - cx) + (gy - cy) * (gy - cy);

                let better = if d_sq < best_d_sq - 1e-6 {
                    true
                } else if (d_sq - best_d_sq).abs() <= 1e-6 && c_sq < best_c_sq {
                    true
                } else {
                    false
                };
                if better {
                    best_d_sq = d_sq;
                    best_c_sq = c_sq;
                    best_idx = Some(idx);
                }
            }
        }
        best_idx
    }

    pub fn start_preview(&mut self, arrow_idx: usize) {
        if arrow_idx >= self.arrows.len() {
            return;
        }
        if !matches!(self.arrows[arrow_idx].anim, ArrowAnim::Idle) {
            return;
        }
        let (pts, blocked) = self.build_preview_trace(arrow_idx);
        self.preview_arrow = Some((arrow_idx, pts, blocked));
    }

    pub fn clear_preview(&mut self) {
        self.preview_arrow = None;
    }

    fn build_preview_trace(&self, arrow_idx: usize) -> (Vec<(f32, f32)>, bool) {
        let n = self.level.grid_size as i32;
        let a = &self.arrows[arrow_idx];
        let mut dir = a.spec.direction;
        let (hr, hc) = a.spec.path[0];
        let mut pts = vec![(hc as f32 + 0.5, hr as f32 + 0.5)];
        let (mut dr, mut dc) = dir.delta();
        let mut r = hr as i32 + dr;
        let mut c = hc as i32 + dc;
        let mut visited = vec![false; (n * n) as usize];

        while r >= 0 && r < n && c >= 0 && c < n {
            let idx = r as usize * n as usize + c as usize;
            if visited[idx] {
                break;
            }
            visited[idx] = true;
            pts.push((c as f32 + 0.5, r as f32 + 0.5));
            if let Some(dt) = self.active_dots[idx] {
                if let Some(nd) = dt.to_direction() {
                    dir = nd;
                }
            }
            let d = dir.delta();
            dr = d.0;
            dc = d.1;
            r += dr;
            c += dc;
        }

        for i in 1..=2 {
            pts.push(((c + dc * i) as f32 + 0.5, (r + dr * i) as f32 + 0.5));
        }
        let blocked = self.is_arrow_blocked(arrow_idx);
        (pts, blocked)
    }

    fn find_partner(&self, arrow_idx: usize) -> Option<usize> {
        let a = &self.arrows[arrow_idx];
        if a.spec.mechanic != SnakeMechanic::ColorLock {
            return None;
        }
        let grp = a.spec.color_group?;
        self.arrows.iter().position(|other| {
            other.id != arrow_idx
                && !matches!(other.anim, ArrowAnim::Gone | ArrowAnim::Exiting { .. })
                && other.spec.color_group == Some(grp)
        })
    }

    fn compute_exit_trace(
        &self,
        arrow_idx: usize,
        ignore_idx: Option<usize>,
    ) -> (bool, Vec<(u8, u8)>, Vec<(u8, u8, OrphanDotType)>, ArrowDirection, Option<(u8, u8)>, Option<usize>) {
        let n = self.level.grid_size as i32;
        let a = &self.arrows[arrow_idx];
        let mut dir = a.spec.direction;
        let (hr, hc) = a.spec.path[0];
        let (mut dr, mut dc) = dir.delta();
        let mut r = hr as i32 + dr;
        let mut c = hc as i32 + dc;
        let mut visited = vec![false; (n * n) as usize];
        let mut trace = Vec::new();
        let mut consumed = Vec::new();

        while r >= 0 && r < n && c >= 0 && c < n {
            let idx = r as usize * n as usize + c as usize;
            if visited[idx] {
                return (true, trace, consumed, dir, Some((r as u8, c as u8)), None);
            }
            visited[idx] = true;

            if let Some(dt) = self.active_dots[idx] {
                trace.push((r as u8, c as u8));
                consumed.push((r as u8, c as u8, dt));
                if let Some(nd) = dt.to_direction() {
                    dir = nd;
                }
            } else {
                let owner = self.cell_owner[idx];
                if owner >= 0
                    && owner as usize != arrow_idx
                    && Some(owner as usize) != ignore_idx
                {
                    return (
                        true,
                        trace,
                        consumed,
                        dir,
                        Some((r as u8, c as u8)),
                        Some(owner as usize),
                    );
                }
                trace.push((r as u8, c as u8));
            }

            let d = dir.delta();
            dr = d.0;
            dc = d.1;
            r += dr;
            c += dc;
        }

        (false, trace, consumed, dir, None, None)
    }

    pub fn is_arrow_blocked(&self, arrow_idx: usize) -> bool {
        if let Some(p) = self.find_partner(arrow_idx) {
            let (b1, ..) = self.compute_exit_trace(arrow_idx, Some(p));
            let (b2, ..) = self.compute_exit_trace(p, Some(arrow_idx));
            b1 || b2
        } else {
            self.compute_exit_trace(arrow_idx, None).0
        }
    }

    pub fn find_hint_arrow(&self) -> Option<usize> {
        for (i, a) in self.arrows.iter().enumerate() {
            if matches!(a.anim, ArrowAnim::Idle) && !self.is_arrow_blocked(i) {
                return Some(i);
            }
        }
        None
    }

    pub fn trigger_hint(&mut self) -> Option<usize> {
        let idx = self.find_hint_arrow()?;
        self.arrows[idx].hint_timer = 3.2;
        Some(idx)
    }

    pub fn tap_arrow(&mut self, arrow_idx: usize, viewport_cells_margin: f32) -> (TapOutcome, GameEvents) {
        let mut events = GameEvents::default();
        if self.is_complete || self.is_game_over || arrow_idx >= self.arrows.len() {
            return (TapOutcome::Ignored, events);
        }
        if !matches!(self.arrows[arrow_idx].anim, ArrowAnim::Idle) {
            return (TapOutcome::Ignored, events);
        }

        self.moves_used += 1;

        if let Some(partner_idx) = self.find_partner(arrow_idx) {
            let (b1, t1, c1, dir1, cell1, blk1) = self.compute_exit_trace(arrow_idx, Some(partner_idx));
            let (b2, t2, c2, dir2, cell2, blk2) = self.compute_exit_trace(partner_idx, Some(arrow_idx));
            if b1 || b2 {
                // Only animate & highlight the actually colliding pair arrow(s)!
                let mut srcs = Vec::new();
                let mut blks = Vec::new();
                let mut focus_cell = None;
                if b1 {
                    self.start_blocked(arrow_idx, &t1, dir1);
                    srcs.push(arrow_idx);
                    if let Some(ba) = blk1 {
                        blks.push(ba);
                    }
                    focus_cell = cell1;
                }
                if b2 {
                    self.start_blocked(partner_idx, &t2, dir2);
                    srcs.push(partner_idx);
                    if let Some(ba) = blk2 {
                        blks.push(ba);
                    }
                    if focus_cell.is_none() {
                        focus_cell = cell2;
                    }
                }
                let (hr, hc) = self.arrows[srcs[0]].spec.path[0];
                let (fr, fc) = focus_cell.unwrap_or((hr, hc));
                let (hit_x, hit_y) = (fc as f32 + 0.5, fr as f32 + 0.5);
                self.last_collision = Some(CollisionHighlight {
                    hit_x,
                    hit_y,
                    source_arrows: srcs,
                    blocker_arrows: blks,
                    timer: 1.9,
                });
                events.collision_focus = Some((hit_x, hit_y));
                self.apply_life_lost(&mut events);
                events.blocked = true;
                return (TapOutcome::Blocked, events);
            } else {
                self.last_collision = None;
                for &(r, c, _) in c1.iter().chain(c2.iter()) {
                    let cell = r as usize * self.level.grid_size as usize + c as usize;
                    self.active_dots[cell] = None;
                }
                self.start_exit(arrow_idx, &t1, &c1, dir1, viewport_cells_margin);
                self.start_exit(partner_idx, &t2, &c2, dir2, viewport_cells_margin);
                self.register_success();
                events.exited = true;
                return (TapOutcome::Exited, events);
            }
        }

        let (blocked, trace, consumed, end_dir, blocker_cell, blocker_arrow) =
            self.compute_exit_trace(arrow_idx, None);
        if blocked {
            self.start_blocked(arrow_idx, &trace, end_dir);
            let (hr, hc) = self.arrows[arrow_idx].spec.path[0];
            let (fr, fc) = blocker_cell.unwrap_or((hr, hc));
            let (hit_x, hit_y) = (fc as f32 + 0.5, fr as f32 + 0.5);
            self.last_collision = Some(CollisionHighlight {
                hit_x,
                hit_y,
                source_arrows: vec![arrow_idx],
                blocker_arrows: blocker_arrow.into_iter().collect(),
                timer: 1.9,
            });
            events.collision_focus = Some((hit_x, hit_y));
            self.apply_life_lost(&mut events);
            events.blocked = true;
            return (TapOutcome::Blocked, events);
        }
        self.last_collision = None;

        for &(r, c, _) in &consumed {
            let cell = r as usize * self.level.grid_size as usize + c as usize;
            self.active_dots[cell] = None;
        }
        self.start_exit(arrow_idx, &trace, &consumed, end_dir, viewport_cells_margin);
        self.register_success();
        events.exited = true;
        (TapOutcome::Exited, events)
    }

    fn apply_life_lost(&mut self, events: &mut GameEvents) {
        self.tap_streak = 0;
        self.streak_timer = 0.0;
        self.lives -= 1;
        self.lives_lost += 1;
        self.wrong_flash_timer = 0.20;
        events.life_lost = true;
        if self.lives <= 0 {
            self.is_game_over = true;
            events.game_over = true;
        }
        self.static_dirty = true;
    }

    fn register_success(&mut self) {
        if self.streak_timer > 0.0 {
            self.tap_streak += 1;
        } else {
            self.tap_streak = 1;
        }
        self.streak_timer = 2.0;
        if self.tap_streak >= 2 && self.tap_streak > self.max_tap_streak {
            self.max_tap_streak = self.tap_streak;
        }
    }

    fn start_exit(
        &mut self,
        arrow_idx: usize,
        trace: &[(u8, u8)],
        consumed: &[(u8, u8, OrphanDotType)],
        end_dir: ArrowDirection,
        viewport_margin: f32,
    ) {
        let n = self.level.grid_size as usize;
        // Free occupancy immediately so continuous rapid taps work on unlocked chains!
        for &(r, c) in &self.arrows[arrow_idx].spec.path {
            let cell = r as usize * n + c as usize;
            if cell < self.cell_owner.len() && self.cell_owner[cell] == arrow_idx as i32 {
                self.cell_owner[cell] = -1;
            }
        }

        let spec = &self.arrows[arrow_idx].spec;
        let path_pts: Vec<(f32, f32)> = spec
            .path
            .iter()
            .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
            .collect();

        // Build extension from farthest offscreen point -> first step past head
        // Note: path_pts is (x = col + 0.5, y = row + 0.5), whereas trace is (row, col).
        let mut ext: Vec<(f32, f32)> = Vec::new();
        let (last_x, last_y) = if let Some(&last) = trace.last() {
            (last.1 as f32 + 0.5, last.0 as f32 + 0.5)
        } else {
            path_pts[0]
        };
        let (dr, dc) = end_dir.delta();
        let off_cells = (viewport_margin + 2.0).max(3.0);
        let far_x = last_x + dc as f32 * off_cells;
        let far_y = last_y + dr as f32 * off_cells;
        ext.push((far_x, far_y));
        for &(tr, tc) in trace.iter().rev() {
            ext.push((tc as f32 + 0.5, tr as f32 + 0.5));
        }

        let ext_count = ext.len();
        let mut track = ext;
        track.extend_from_slice(&path_pts);

        let mut dist = Vec::with_capacity(track.len());
        dist.push(0.0f32);
        for i in 1..track.len() {
            let dx = track[i].0 - track[i - 1].0;
            let dy = track[i].1 - track[i - 1].1;
            dist.push(dist[i - 1] + (dx * dx + dy * dy).sqrt());
        }

        let head_dist = dist[ext_count];
        let tail_dist = *dist.last().unwrap();

        let speed_mult = match self.arrow_speed_index {
            0 => 1.55,
            2 => 0.55,
            _ => 1.0,
        };
        let duration = (tail_dist * 0.080 * speed_mult).clamp(0.18, 2.5);

        let mut pop_thresholds = Vec::with_capacity(path_pts.len());
        let mut pop_cells = Vec::with_capacity(path_pts.len());
        for i in (0..path_pts.len()).rev() {
            let thr = if tail_dist > 1e-5 {
                (tail_dist - dist[ext_count + i]) / tail_dist
            } else {
                0.0
            };
            pop_thresholds.push(thr.clamp(0.0, 1.0));
            pop_cells.push(spec.path[i]);
        }

        let mut consumed_dots = Vec::new();
        for &(dr_c, dc_c, dt) in consumed {
            let px = dc_c as f32 + 0.5;
            let py = dr_c as f32 + 0.5;
            for (ti, &(tx, ty)) in track.iter().enumerate() {
                if (tx - px).abs() < 0.05 && (ty - py).abs() < 0.05 {
                    consumed_dots.push((dr_c, dc_c, dt, dist[ti]));
                    break;
                }
            }
        }

        self.arrows[arrow_idx].anim = ArrowAnim::Exiting {
            progress: 0.0,
            duration,
            track,
            dist,
            head_dist,
            tail_dist,
            pop_thresholds,
            pop_cells,
            pop_cursor: 0,
            consumed_dots,
        };
        self.static_dirty = true;
    }

    fn start_blocked(&mut self, arrow_idx: usize, trace: &[(u8, u8)], end_dir: ArrowDirection) {
        let spec = &self.arrows[arrow_idx].spec;
        let path_pts: Vec<(f32, f32)> = spec
            .path
            .iter()
            .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
            .collect();

        let mut pts: Vec<(f32, f32)> = trace
            .iter()
            .map(|&(r, c)| (c as f32 + 0.5, r as f32 + 0.5))
            .collect();
        let last_pt = pts.last().copied().unwrap_or(path_pts[0]);
        let (dr, dc) = end_dir.delta();
        pts.push((last_pt.0 + dc as f32 * 0.48, last_pt.1 + dr as f32 * 0.48));
        pts.reverse();

        let ext_len = pts.len();
        let mut track = pts;
        track.extend_from_slice(&path_pts);

        let mut dist = Vec::with_capacity(track.len());
        dist.push(0.0f32);
        for i in 1..track.len() {
            let dx = track[i].0 - track[i - 1].0;
            let dy = track[i].1 - track[i - 1].1;
            dist.push(dist[i - 1] + (dx * dx + dy * dy).sqrt());
        }

        let head_dist = dist[ext_len];
        let tail_dist = *dist.last().unwrap();
        let duration = 0.14 + (ext_len.saturating_sub(1) as f32) * 0.055;

        self.arrows[arrow_idx].anim = ArrowAnim::Blocked {
            time: 0.0,
            duration,
            max_slide: head_dist,
            track,
            dist,
            head_dist,
            tail_dist,
        };
        self.static_dirty = true;
    }

    pub fn tick(&mut self, raw_dt: f32) -> GameEvents {
        // CRITICAL: Clamp dt so even an OS stall can NEVER skip an exit animation!
        let dt = raw_dt.clamp(0.0, 1.0 / 30.0);
        let mut events = GameEvents::default();

        if self.wrong_flash_timer > 0.0 {
            self.wrong_flash_timer = (self.wrong_flash_timer - dt).max(0.0);
        }
        if let Some(ref mut col) = self.last_collision {
            col.timer -= dt;
            if col.timer <= 0.0 {
                self.last_collision = None;
            }
        }
        if self.streak_timer > 0.0 {
            self.streak_timer = (self.streak_timer - dt).max(0.0);
            if self.streak_timer == 0.0 {
                self.tap_streak = 0;
            }
        }
        if self.skin.has_flow() {
            self.flow_phase = (self.flow_phase + dt * 0.22).fract();
        }

        // Update pop ripples
        for p in &mut self.popping_cells {
            p.elapsed += dt;
        }
        self.popping_cells.retain(|p| p.elapsed < 0.55);

        let n = self.level.grid_size as usize;
        let mut newly_gone = false;

        for a in &mut self.arrows {
            if a.hint_timer > 0.0 {
                a.hint_timer = (a.hint_timer - dt).max(0.0);
            }
            match &mut a.anim {
                ArrowAnim::Exiting {
                    progress,
                    duration,
                    pop_thresholds,
                    pop_cells,
                    pop_cursor,
                    ..
                } => {
                    *progress += dt / (*duration).max(0.05);
                    while *pop_cursor < pop_thresholds.len() && *progress >= pop_thresholds[*pop_cursor] {
                        let (pr, pc) = pop_cells[*pop_cursor];
                        self.popping_cells.push(PopCell {
                            row: pr,
                            col: pc,
                            elapsed: 0.0,
                        });
                        let cidx = pr as usize * n + pc as usize;
                        if cidx < self.cleared_dot_cells.len() && !self.cleared_dot_cells[cidx] {
                            self.cleared_dot_cells[cidx] = true;
                            self.cleared_arrow_dots_count += 1;
                        }
                        *pop_cursor += 1;
                    }
                    if *progress >= 1.0 {
                        a.anim = ArrowAnim::Gone;
                        newly_gone = true;
                    }
                }
                ArrowAnim::Blocked { time, duration, .. } => {
                    *time += dt;
                    if *time >= *duration {
                        a.anim = ArrowAnim::Idle;
                        self.static_dirty = true;
                    }
                }
                ArrowAnim::LockedRattle { time } => {
                    *time += dt;
                    if *time >= 0.26 {
                        a.anim = ArrowAnim::Idle;
                        self.static_dirty = true;
                    }
                }
                ArrowAnim::Idle | ArrowAnim::Gone => {}
            }
        }

        if newly_gone {
            self.static_dirty = true;
            if self.remaining_arrows() == 0 && !self.is_complete {
                self.is_complete = true;
                events.completed = true;
            } else if !self.is_complete && !self.is_game_over && self.check_deadlock() {
                self.is_deadlocked = true;
                events.deadlocked = true;
            }
        }

        events
    }

    pub fn check_deadlock(&self) -> bool {
        let mut any_alive = false;
        for a in &self.arrows {
            if matches!(a.anim, ArrowAnim::Exiting { .. }) {
                return false;
            }
            if !matches!(a.anim, ArrowAnim::Gone) {
                any_alive = true;
            }
        }
        if !any_alive {
            return false;
        }
        for (i, a) in self.arrows.iter().enumerate() {
            if matches!(a.anim, ArrowAnim::Gone) {
                continue;
            }
            if !self.is_arrow_blocked(i) {
                return false;
            }
        }
        true
    }
}

fn build_liquid_segs(arrow_idx: usize, cell_count: usize) -> Vec<(f32, f32)> {
    let mut seed = (arrow_idx as u64).wrapping_mul(0x9E3779B97F4A7C15) ^ 0xBF58476D1CE4E5B9;
    let mut next_f = || -> f32 {
        seed = seed.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = seed;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^= z >> 31;
        (z & 0xFFFF) as f32 / 65536.0
    };
    let count = if cell_count <= 3 { 1 } else { 2 };
    let mut segs = Vec::with_capacity(count);
    for _ in 0..count {
        let seg_len = 0.06 + next_f() * 0.14;
        let start = next_f() * (1.0 - seg_len);
        segs.push((start, seg_len));
    }
    segs
}

/// Slice a polyline track between `from` and `to` cumulative distances.
pub fn slice_track(track: &[(f32, f32)], dist: &[f32], from: f32, to: f32) -> Vec<(f32, f32)> {
    if track.is_empty() || dist.is_empty() {
        return Vec::new();
    }
    if from >= to {
        return vec![lerp_track(track, dist, from)];
    }
    let mut pts = Vec::with_capacity(track.len() + 2);
    pts.push(lerp_track(track, dist, from));
    for i in 0..dist.len() {
        if dist[i] > from && dist[i] < to {
            pts.push(track[i]);
        }
    }
    pts.push(lerp_track(track, dist, to));
    pts
}

fn lerp_track(track: &[(f32, f32)], dist: &[f32], s: f32) -> (f32, f32) {
    if s <= dist[0] {
        return track[0];
    }
    let last = dist.len() - 1;
    if s >= dist[last] {
        return track[last];
    }
    for i in 0..last {
        if s >= dist[i] && s <= dist[i + 1] {
            let span = dist[i + 1] - dist[i];
            let t = if span > 1e-6 { (s - dist[i]) / span } else { 0.0 };
            return (
                track[i].0 + (track[i + 1].0 - track[i].0) * t,
                track[i].1 + (track[i + 1].1 - track[i].1) * t,
            );
        }
    }
    track[last]
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{Difficulty, MaskShape};

    #[test]
    fn edge_exit_tracks_remain_strictly_orthogonal() {
        let level = LevelData {
            level_number: 1,
            grid_size: 10,
            mask_shape: MaskShape::Square,
            difficulty: Difficulty::Easy,
            pattern_name: "Test".into(),
            arrows: vec![
                ArrowSpec {
                    direction: ArrowDirection::Up,
                    mechanic: SnakeMechanic::Standard,
                    is_part_of_pattern: true,
                    color_group: None,
                    path: vec![(0, 5), (1, 5), (1, 6)],
                },
                ArrowSpec {
                    direction: ArrowDirection::Left,
                    mechanic: SnakeMechanic::Standard,
                    is_part_of_pattern: true,
                    color_group: None,
                    path: vec![(7, 0), (7, 1)],
                },
            ],
            solution_order: vec![0, 1],
            mask: vec![true; 100],
            orphan_dots: Vec::new(),
        };

        let mut sess = GameSession::new(level, ArrowSkin::Classic, 1);
        for idx in 0..2 {
            let (outcome, _) = sess.tap_arrow(idx, 12.0);
            assert_eq!(outcome, TapOutcome::Exited);
            if let ArrowAnim::Exiting { ref track, .. } = sess.arrows[idx].anim {
                for w in track.windows(2) {
                    let dx = (w[1].0 - w[0].0).abs();
                    let dy = (w[1].1 - w[0].1).abs();
                    assert!(
                        dx < 1e-4 || dy < 1e-4,
                        "Non-orthogonal segment {:?} -> {:?} for arrow {}",
                        w[0],
                        w[1],
                        idx
                    );
                }
            } else {
                panic!("Expected Exiting animation");
            }
        }
    }
}
