use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum ArrowDirection {
    Up = 0,
    Down = 1,
    Left = 2,
    Right = 3,
}

impl ArrowDirection {
    #[inline]
    pub fn from_u8(v: u8) -> Self {
        match v & 3 {
            0 => Self::Up,
            1 => Self::Down,
            2 => Self::Left,
            _ => Self::Right,
        }
    }

    #[inline]
    pub fn delta(self) -> (i32, i32) {
        match self {
            Self::Up => (-1, 0),
            Self::Down => (1, 0),
            Self::Left => (0, -1),
            Self::Right => (0, 1),
        }
    }

    #[inline]
    pub fn rotation_radians(self) -> f32 {
        match self {
            Self::Right => 0.0,
            Self::Down => std::f32::consts::FRAC_PI_2,
            Self::Left => std::f32::consts::PI,
            Self::Up => -std::f32::consts::FRAC_PI_2,
        }
    }

    #[inline]
    pub fn from_delta(dr: i32, dc: i32) -> Self {
        match (dr, dc) {
            (-1, 0) => Self::Up,
            (1, 0) => Self::Down,
            (0, -1) => Self::Left,
            _ => Self::Right,
        }
    }

    #[inline]
    pub fn to_dot_type(self) -> OrphanDotType {
        match self {
            Self::Up => OrphanDotType::Up,
            Self::Down => OrphanDotType::Down,
            Self::Left => OrphanDotType::Left,
            Self::Right => OrphanDotType::Right,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum SnakeMechanic {
    Standard = 0,
    ColorLock = 1,
}

impl SnakeMechanic {
    #[inline]
    pub fn from_u8(v: u8) -> Self {
        match v & 3 {
            1 => Self::ColorLock,
            _ => Self::Standard,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum OrphanDotType {
    Up = 0,
    Down = 1,
    Left = 2,
    Right = 3,
    Neutral = 4,
}

impl OrphanDotType {
    #[inline]
    pub fn from_u8(v: u8) -> Self {
        match v {
            0 => Self::Up,
            1 => Self::Down,
            2 => Self::Left,
            3 => Self::Right,
            _ => Self::Neutral,
        }
    }

    #[inline]
    pub fn to_direction(self) -> Option<ArrowDirection> {
        match self {
            Self::Up => Some(ArrowDirection::Up),
            Self::Down => Some(ArrowDirection::Down),
            Self::Left => Some(ArrowDirection::Left),
            Self::Right => Some(ArrowDirection::Right),
            Self::Neutral => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum MaskShape {
    Square = 0,
    LongRectangle = 1,
    Circle = 2,
    Heart = 3,
    Star = 4,
    Diamond = 5,
    Hexagon = 6,
    Blob = 7,
    Cat = 8,
    Dog = 9,
    Frog = 10,
    Fox = 11,
    Tiger = 12,
    Panda = 13,
    Fish = 14,
    Bird = 15,
    Butterfly = 16,
    Guitar = 17,
    Tree = 18,
    House = 19,
    Crown = 20,
    Saturn = 21,
    Plus = 22,
    TShape = 23,
    LShape = 24,
    HShape = 25,
    UShape = 26,
    ZShape = 27,
    XCross = 28,
    ArrowUp = 29,
    ArrowRight = 30,
    Chevron = 31,
    Staircase = 32,
    Trapezoid = 33,
    Parallelogram = 34,
    Pentagon = 35,
    Octagon = 36,
    Pinwheel = 37,
    Gear = 38,
    LightningBolt = 39,
    Star4 = 40,
    Ribbon = 41,
    Flower = 42,
    SpinningTop = 43,
    Lollipop = 44,
    IceCream = 45,
    CrescentMoon = 46,
    GiftBox = 47,
    Anchor = 48,
    Shield = 49,
    Rocket = 50,
    Sun = 51,
    Cloud = 52,
    Umbrella = 53,
    Key = 54,
    Bowtie = 55,
    Gem = 56,
    Snowflake = 57,
    TeddyBear = 58,
    Globe = 59,
    Castle = 60,
}

impl MaskShape {
    pub fn from_u8(v: u8) -> Self {
        match v {
            0 => Self::Square,
            1 => Self::LongRectangle,
            2 => Self::Circle,
            3 => Self::Heart,
            4 => Self::Star,
            5 => Self::Diamond,
            6 => Self::Hexagon,
            7 => Self::Blob,
            8 => Self::Cat,
            9 => Self::Dog,
            10 => Self::Frog,
            11 => Self::Fox,
            12 => Self::Tiger,
            13 => Self::Panda,
            14 => Self::Fish,
            15 => Self::Bird,
            16 => Self::Butterfly,
            17 => Self::Guitar,
            18 => Self::Tree,
            19 => Self::House,
            20 => Self::Crown,
            21 => Self::Saturn,
            22 => Self::Plus,
            23 => Self::TShape,
            24 => Self::LShape,
            25 => Self::HShape,
            26 => Self::UShape,
            27 => Self::ZShape,
            28 => Self::XCross,
            29 => Self::ArrowUp,
            30 => Self::ArrowRight,
            31 => Self::Chevron,
            32 => Self::Staircase,
            33 => Self::Trapezoid,
            34 => Self::Parallelogram,
            35 => Self::Pentagon,
            36 => Self::Octagon,
            37 => Self::Pinwheel,
            38 => Self::Gear,
            39 => Self::LightningBolt,
            40 => Self::Star4,
            41 => Self::Ribbon,
            42 => Self::Flower,
            43 => Self::SpinningTop,
            44 => Self::Lollipop,
            45 => Self::IceCream,
            46 => Self::CrescentMoon,
            47 => Self::GiftBox,
            48 => Self::Anchor,
            49 => Self::Shield,
            50 => Self::Rocket,
            51 => Self::Sun,
            52 => Self::Cloud,
            53 => Self::Umbrella,
            54 => Self::Key,
            55 => Self::Bowtie,
            56 => Self::Gem,
            57 => Self::Snowflake,
            58 => Self::TeddyBear,
            59 => Self::Globe,
            60 => Self::Castle,
            _ => Self::Square,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[repr(u8)]
pub enum Difficulty {
    Tutorial = 0,
    Easy = 1,
    Medium = 2,
    Hard = 3,
    Expert = 4,
    Master = 5,
    Legend = 6,
}

impl Difficulty {
    pub fn from_u8(v: u8) -> Self {
        match v {
            0 => Self::Tutorial,
            1 => Self::Easy,
            2 => Self::Medium,
            3 => Self::Hard,
            4 => Self::Expert,
            5 => Self::Master,
            6 => Self::Legend,
            _ => Self::Medium,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Tutorial => "Tutorial",
            Self::Easy => "Easy",
            Self::Medium => "Medium",
            Self::Hard => "Hard",
            Self::Expert => "Expert",
            Self::Master => "Master",
            Self::Legend => "Legend",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LevelType {
    Tutorial,
    Normal,
    Boss,
    God,
}

impl LevelType {
    pub fn label(self) -> &'static str {
        match self {
            Self::Tutorial => "Tutorial",
            Self::Normal => "",
            Self::Boss => "Boss",
            Self::God => "God",
        }
    }

    pub fn is_special(self) -> bool {
        matches!(self, Self::Boss | Self::God)
    }
}

pub const TUTORIAL_LEVELS: u64 = 3;
pub const MAX_GAMEPLAY_LIVES: i32 = 3;
pub const MAX_LIVES: i32 = 5;
pub const HEART_REGEN_SECS: i64 = 600;

#[inline]
pub fn level_type_for(level: u64) -> LevelType {
    if level <= TUTORIAL_LEVELS {
        return LevelType::Tutorial;
    }
    let pos = ((level - TUTORIAL_LEVELS - 1) % 7) + 1;
    if pos == 7 {
        LevelType::God
    } else if pos == 4 {
        LevelType::Boss
    } else {
        LevelType::Normal
    }
}

#[inline]
pub fn boss_cycle_count(level: u64) -> u64 {
    if level <= TUTORIAL_LEVELS {
        0
    } else {
        ((level - TUTORIAL_LEVELS - 1) / 7) + 1
    }
}

#[inline]
pub fn god_cycle_count(level: u64) -> u64 {
    if level < 10 {
        0
    } else {
        ((level - 10) / 7) + 1
    }
}

pub fn grid_size_for_level(level: u64) -> u8 {
    if level <= TUTORIAL_LEVELS {
        return 10;
    }
    match level_type_for(level) {
        LevelType::Boss => {
            let cycle = boss_cycle_count(level).min(25) as f64;
            (27.0 + (cycle - 1.0) * (13.0 / 19.0)).round().clamp(27.0, 40.0) as u8
        }
        LevelType::God => {
            let cycle = god_cycle_count(level).min(25) as f64;
            (27.0 + (cycle - 1.0) * (13.0 / 19.0)).round().clamp(27.0, 40.0) as u8
        }
        LevelType::Normal => {
            if level < 20 {
                (15.0 + (level as f64 - 4.0) * (9.0 / 15.0)).round().clamp(15.0, 24.0) as u8
            } else {
                (25.0 + (level.min(500) as f64 - 20.0) * (10.0 / 480.0)).round().clamp(25.0, 35.0) as u8
            }
        }
        LevelType::Tutorial => 10,
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct OrphanDot {
    pub row: u8,
    pub col: u8,
    pub dot_type: OrphanDotType,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ArrowSpec {
    pub direction: ArrowDirection,
    pub mechanic: SnakeMechanic,
    pub is_part_of_pattern: bool,
    pub color_group: Option<u8>,
    /// path[0] is head (row, col), path[last] is tail.
    pub path: Vec<(u8, u8)>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LevelData {
    pub level_number: u64,
    pub grid_size: u8,
    pub mask_shape: MaskShape,
    pub difficulty: Difficulty,
    pub pattern_name: String,
    pub arrows: Vec<ArrowSpec>,
    pub solution_order: Vec<u16>,
    /// Flat row-major `grid_size * grid_size` mask.
    pub mask: Vec<bool>,
    pub orphan_dots: Vec<OrphanDot>,
}
