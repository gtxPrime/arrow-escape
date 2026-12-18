use chrono::{Datelike, Local, NaiveDate};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::PathBuf;

use crate::model::{HEART_REGEN_SECS, MAX_LIVES};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LevelResult {
    pub level_number: u64,
    pub stars: u8,
    pub score: u32,
    pub moves_used: u32,
    pub lives_lost: u32,
    pub max_tap_streak: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default)]
pub struct ProgressState {
    pub lives: i32,
    pub next_heart_epoch: Option<i64>,
    pub current_level: u64,
    pub highest_unlocked_level: u64,
    pub total_score: u32,
    pub coins: u32,
    pub hints: u32,
    pub equipped_skin: String,
    pub arrow_speed_index: u8, // 0=Slow, 1=Normal, 2=Fast
    pub sound_enabled: bool,
    pub music_enabled: bool,
    pub vibration_enabled: bool,
    pub time_limit_enabled: bool,
    pub show_fps: bool,
    pub streak_days: u32,
    pub last_played_date: Option<String>,
    pub last_daily_coin_date: Option<String>,
    pub daily_streak_reward_claimed_date: Option<String>,
    pub level_results: HashMap<u64, LevelResult>,
    pub daily_challenge_results: HashMap<String, u8>, // YYYY-MM-DD -> stars
    pub daily_challenge_month: Option<String>,
    pub daily_challenge_seeds: HashMap<u32, u64>,
    pub has_seen_zoom_hint: bool,
    pub has_seen_40x40_warning: bool,
    #[serde(skip)]
    pub demo_mode: bool,
    #[serde(skip)]
    save_path: Option<PathBuf>,
}

impl Default for ProgressState {
    fn default() -> Self {
        Self {
            lives: MAX_LIVES,
            next_heart_epoch: None,
            current_level: 1,
            highest_unlocked_level: 1,
            total_score: 0,
            coins: 30,
            hints: 2,
            equipped_skin: "classic".to_string(),
            arrow_speed_index: 1,
            sound_enabled: true,
            music_enabled: true,
            vibration_enabled: true,
            time_limit_enabled: true,
            show_fps: false,
            streak_days: 0,
            last_played_date: None,
            last_daily_coin_date: None,
            daily_streak_reward_claimed_date: None,
            level_results: HashMap::new(),
            daily_challenge_results: HashMap::new(),
            daily_challenge_month: None,
            daily_challenge_seeds: HashMap::new(),
            has_seen_zoom_hint: false,
            has_seen_40x40_warning: false,
            demo_mode: false,
            save_path: None,
        }
    }
}

impl ProgressState {
    pub fn load_or_create(dir: PathBuf) -> Self {
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join("progress.json");
        let mut state = if let Ok(data) = std::fs::read_to_string(&path) {
            serde_json::from_str::<ProgressState>(&data).unwrap_or_default()
        } else {
            ProgressState::default()
        };
        state.save_path = Some(path);
        state.refresh_hearts();
        state.record_daily_play();
        state
    }

    pub fn save(&self) {
        if let Some(ref p) = self.save_path {
            if let Ok(json) = serde_json::to_string_pretty(self) {
                let _ = std::fs::write(p, json);
            }
        }
    }

    pub fn reset_progress(&mut self) {
        let path = self.save_path.clone();
        *self = ProgressState::default();
        self.save_path = path;
        self.save();
    }

    pub fn today_key() -> String {
        let now = Local::now().date_naive();
        format!("{:04}-{:02}-{:02}", now.year(), now.month(), now.day())
    }

    pub fn effective_lives(&self) -> i32 {
        if self.demo_mode {
            return 999;
        }
        let Some(next) = self.next_heart_epoch else {
            return self.lives;
        };
        let now = Local::now().timestamp();
        if now < next {
            return self.lives;
        }
        let restored = 1 + ((now - next) / HEART_REGEN_SECS) as i32;
        (self.lives + restored).clamp(0, MAX_LIVES)
    }

    pub fn refresh_hearts(&mut self) {
        if self.demo_mode {
            return;
        }
        let eff = self.effective_lives();
        if eff != self.lives {
            self.lives = eff;
            if self.lives >= MAX_LIVES {
                self.next_heart_epoch = None;
            } else if let Some(next) = self.next_heart_epoch {
                let now = Local::now().timestamp();
                let mut cur = next;
                while cur <= now {
                    cur += HEART_REGEN_SECS;
                }
                self.next_heart_epoch = Some(cur);
            }
            self.save();
        }
    }

    pub fn secs_until_next_heart(&self) -> Option<i64> {
        if self.demo_mode || self.effective_lives() >= MAX_LIVES {
            return None;
        }
        let next = self.next_heart_epoch?;
        let now = Local::now().timestamp();
        Some((next - now).max(0))
    }

    pub fn consume_heart(&mut self) {
        if self.demo_mode {
            return;
        }
        self.refresh_hearts();
        if self.lives > 0 {
            self.lives -= 1;
            if self.next_heart_epoch.is_none() {
                self.next_heart_epoch = Some(Local::now().timestamp() + HEART_REGEN_SECS);
            }
            self.save();
        }
    }

    pub fn add_heart(&mut self, amount: i32) {
        self.refresh_hearts();
        self.lives = (self.lives + amount).clamp(0, MAX_LIVES);
        if self.lives >= MAX_LIVES {
            self.next_heart_epoch = None;
        }
        self.save();
    }

    pub fn record_daily_play(&mut self) {
        let today = Self::today_key();
        if self.last_played_date.as_deref() == Some(&today) {
            return;
        }
        if let Some(ref prev_s) = self.last_played_date {
            if let (Ok(prev_d), Ok(cur_d)) = (
                NaiveDate::parse_from_str(prev_s, "%Y-%m-%d"),
                NaiveDate::parse_from_str(&today, "%Y-%m-%d"),
            ) {
                let diff = (cur_d - prev_d).num_days();
                if diff == 1 {
                    self.streak_days += 1;
                } else {
                    self.streak_days = 1;
                }
            } else {
                self.streak_days = 1;
            }
        } else {
            self.streak_days = 1;
        }
        self.last_played_date = Some(today);
        self.save();
    }

    pub fn has_unclaimed_daily_coin(&self) -> bool {
        self.last_daily_coin_date.as_deref() != Some(&Self::today_key())
    }

    pub fn claim_daily_coin(&mut self) {
        if self.has_unclaimed_daily_coin() {
            self.coins += 20;
            self.last_daily_coin_date = Some(Self::today_key());
            self.save();
        }
    }

    pub fn current_streak_day_in_cycle(&self) -> usize {
        let s = self.streak_days.max(1) as usize;
        ((s - 1) % 7) + 1
    }

    pub fn current_streak_reward(&self) -> [u32; 3] {
        const REWARDS: [[u32; 3]; 7] = [
            [15, 0, 0],
            [20, 0, 0],
            [25, 1, 0],
            [30, 0, 0],
            [35, 1, 0],
            [40, 0, 0],
            [60, 2, 2],
        ];
        REWARDS[self.current_streak_day_in_cycle() - 1]
    }

    pub fn has_unclaimed_streak_reward(&self) -> bool {
        self.daily_streak_reward_claimed_date.as_deref() != Some(&Self::today_key())
    }

    pub fn claim_streak_reward(&mut self) -> [u32; 3] {
        if !self.has_unclaimed_streak_reward() {
            return [0, 0, 0];
        }
        let r = self.current_streak_reward();
        self.coins += r[0];
        self.hints += r[1];
        if r[2] > 0 {
            self.add_heart(r[2] as i32);
        }
        self.daily_streak_reward_claimed_date = Some(Self::today_key());
        self.save();
        r
    }

    pub fn daily_challenge_streak(&self) -> u32 {
        let mut day = Local::now().date_naive();
        let mut streak = 0u32;
        loop {
            let k = format!("{:04}-{:02}-{:02}", day.year(), day.month(), day.day());
            if self.daily_challenge_results.contains_key(&k) {
                streak += 1;
                if let Some(prev) = day.pred_opt() {
                    day = prev;
                } else {
                    break;
                }
            } else {
                break;
            }
        }
        streak
    }

    pub fn calculate_stars(lives_lost: u32, total_arrows: usize, moves_used: u32) -> u8 {
        if lives_lost == 0 && moves_used <= (total_arrows as u32 + 2) {
            3
        } else if lives_lost <= 1 {
            2
        } else {
            1
        }
    }

    pub fn compute_coin_reward(level_number: u64, stars: u8, is_first_clear: bool) -> u32 {
        let base = 10 + (level_number / 10).min(25) as u32 + (stars as u32) * 3;
        if is_first_clear { base } else { base / 3 }
    }

    pub fn record_level_complete(&mut self, res: LevelResult) {
        let lvl = res.level_number;
        let prev_stars = self.level_results.get(&lvl).map(|r| r.stars).unwrap_or(0);
        if res.stars >= prev_stars {
            self.level_results.insert(lvl, res);
        }
        if lvl >= self.highest_unlocked_level && lvl < u64::MAX {
            self.highest_unlocked_level = lvl + 1;
        }
        if lvl >= self.current_level && lvl < u64::MAX {
            self.current_level = lvl + 1;
        }
        self.total_score += 100;
        self.save();
    }

    pub fn is_level_unlocked(&self, level: u64) -> bool {
        self.demo_mode || level <= self.highest_unlocked_level
    }

    pub fn get_stars(&self, level: u64) -> u8 {
        self.level_results.get(&level).map(|r| r.stars).unwrap_or(0)
    }

    pub fn ensure_daily_month(&mut self) -> HashMap<u32, u64> {
        let now = Local::now().date_naive();
        let month_key = format!("{:04}-{:02}", now.year(), now.month());
        if self.daily_challenge_month.as_deref() != Some(&month_key) {
            self.daily_challenge_month = Some(month_key.clone());
            self.daily_challenge_seeds.clear();
            let base = (now.year() as u64) * 10000 + (now.month() as u64) * 100;
            for day in 1..=31u32 {
                self.daily_challenge_seeds
                    .insert(day, base * 7919 + (day as u64) * 104729);
            }
            self.save();
        }
        self.daily_challenge_seeds.clone()
    }
}
