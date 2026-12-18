#[cfg(not(target_os = "android"))]
pub mod app;
#[cfg(not(target_os = "android"))]
pub mod ui_widgets;
#[cfg(target_os = "android")]
pub mod android_engine;

pub mod board_renderer;
pub mod codec;
pub mod game_engine;
pub mod level_gen;
pub mod masks;
pub mod model;
pub mod persistence;
pub mod platform;
pub mod rng;
pub mod solver;
