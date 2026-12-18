use crate::model::{
    ArrowDirection, ArrowSpec, Difficulty, LevelData, MaskShape, OrphanDot, OrphanDotType,
    SnakeMechanic,
};

const MAGIC: [u8; 4] = [0x4C, 0x56, 0x4C, 0x42]; // 'LVLB'
const VERSION: u16 = 2;

pub struct LevelBinaryArchive<'a> {
    data: &'a [u8],
    level_count: u16,
    index_start: usize,
    data_start: usize,
}

impl<'a> LevelBinaryArchive<'a> {
    pub fn from_bytes(bytes: &'a [u8]) -> Result<Self, &'static str> {
        if bytes.len() < 8 || bytes[0..4] != MAGIC {
            return Err("Invalid levels.bin magic");
        }
        let version = u16::from_le_bytes([bytes[4], bytes[5]]);
        if version != VERSION {
            return Err("Unsupported levels.bin version");
        }
        let level_count = u16::from_le_bytes([bytes[6], bytes[7]]);
        let index_start = 8usize;
        let data_start = index_start + (level_count as usize) * 4;
        if bytes.len() < data_start {
            return Err("Truncated levels.bin index table");
        }
        Ok(Self {
            data: bytes,
            level_count,
            index_start,
            data_start,
        })
    }

    pub fn level_count(&self) -> u16 {
        self.level_count
    }

    pub fn decode_level_by_number(&self, level_number: u64) -> Option<LevelData> {
        let idx = usize::try_from(level_number.checked_sub(1)?).ok()?;
        if idx >= self.level_count as usize {
            return None;
        }
        let off_pos = self.index_start + idx * 4;
        let rel_offset = u32::from_le_bytes([
            self.data[off_pos],
            self.data[off_pos + 1],
            self.data[off_pos + 2],
            self.data[off_pos + 3],
        ]) as usize;
        let mut cursor = self.data_start + rel_offset;
        decode_level(self.data, &mut cursor)
    }
}

#[inline]
fn read_u8(data: &[u8], pos: &mut usize) -> Option<u8> {
    let b = *data.get(*pos)?;
    *pos += 1;
    Some(b)
}

#[inline]
fn read_u16(data: &[u8], pos: &mut usize) -> Option<u16> {
    if *pos + 2 > data.len() {
        return None;
    }
    let v = u16::from_le_bytes([data[*pos], data[*pos + 1]]);
    *pos += 2;
    Some(v)
}

fn decode_level(data: &[u8], pos: &mut usize) -> Option<LevelData> {
    let level_number = read_u16(data, pos)? as u64;
    let grid_size = read_u8(data, pos)?;
    let mask_shape = MaskShape::from_u8(read_u8(data, pos)?);
    let difficulty = Difficulty::from_u8(read_u8(data, pos)?);
    let name_len = read_u8(data, pos)? as usize;
    if *pos + name_len > data.len() {
        return None;
    }
    let pattern_name = String::from_utf8_lossy(&data[*pos..*pos + name_len]).into_owned();
    *pos += name_len;

    let arrow_count = read_u16(data, pos)? as usize;
    let mut arrows = Vec::with_capacity(arrow_count);
    for _ in 0..arrow_count {
        let row = read_u8(data, pos)?;
        let col = read_u8(data, pos)?;
        let packed = read_u8(data, pos)?;
        let direction = ArrowDirection::from_u8(packed & 0x03);
        let mechanic = SnakeMechanic::from_u8((packed >> 2) & 0x03);
        let is_part_of_pattern = ((packed >> 4) & 0x01) == 1;
        let color_raw = read_u8(data, pos)?;
        let color_group = if color_raw == 0xFF { None } else { Some(color_raw) };

        let step_count = read_u8(data, pos)? as usize;
        let mut path = Vec::with_capacity(step_count + 1);
        path.push((row, col));
        let (mut cr, mut cc) = (row as i32, col as i32);
        for _ in 0..step_count {
            let step_dir = read_u8(data, pos)?;
            match step_dir {
                0 => cr -= 1,
                1 => cr += 1,
                2 => cc -= 1,
                _ => cc += 1,
            }
            path.push((cr.max(0) as u8, cc.max(0) as u8));
        }

        arrows.push(ArrowSpec {
            direction,
            mechanic,
            is_part_of_pattern,
            color_group,
            path,
        });
    }

    let sol_count = read_u16(data, pos)? as usize;
    let mut solution_order = Vec::with_capacity(sol_count);
    for _ in 0..sol_count {
        let idx = read_u8(data, pos)? as u16;
        solution_order.push(idx);
    }

    let gs = grid_size as usize;
    let mask_bit_count = gs * gs;
    let mask_byte_count = (mask_bit_count + 7) / 8;
    if *pos + mask_byte_count > data.len() {
        return None;
    }
    let mask_bytes = &data[*pos..*pos + mask_byte_count];
    *pos += mask_byte_count;

    let mut mask = vec![false; mask_bit_count];
    for bit in 0..mask_bit_count {
        if (mask_bytes[bit >> 3] & (0x80 >> (bit & 7))) != 0 {
            mask[bit] = true;
        }
    }

    let dot_count = read_u16(data, pos)? as usize;
    let mut orphan_dots = Vec::with_capacity(dot_count);
    for _ in 0..dot_count {
        let row = read_u8(data, pos)?;
        let col = read_u8(data, pos)?;
        let dot_type = OrphanDotType::from_u8(read_u8(data, pos)?);
        orphan_dots.push(OrphanDot { row, col, dot_type });
    }

    Some(LevelData {
        level_number,
        grid_size,
        mask_shape,
        difficulty,
        pattern_name,
        arrows,
        solution_order,
        mask,
        orphan_dots,
    })
}

pub fn encode_levels(levels: &[LevelData]) -> Vec<u8> {
    let mut encoded_levels = Vec::with_capacity(levels.len());
    for l in levels {
        encoded_levels.push(encode_level(l));
    }

    let header_size = 8usize;
    let index_size = levels.len() * 4;
    let data_size: usize = encoded_levels.iter().map(|b| b.len()).sum();
    let mut out = Vec::with_capacity(header_size + index_size + data_size);

    out.extend_from_slice(&MAGIC);
    out.extend_from_slice(&VERSION.to_le_bytes());
    out.extend_from_slice(&(levels.len() as u16).to_le_bytes());

    let mut data_offset = 0u32;
    for enc in &encoded_levels {
        out.extend_from_slice(&data_offset.to_le_bytes());
        data_offset += enc.len() as u32;
    }

    for enc in encoded_levels {
        out.extend_from_slice(&enc);
    }
    out
}

fn encode_level(level: &LevelData) -> Vec<u8> {
    let mut buf = Vec::with_capacity(256 + level.arrows.len() * 12);
    buf.extend_from_slice(&(level.level_number as u16).to_le_bytes());
    buf.push(level.grid_size);
    buf.push(level.mask_shape as u8);
    buf.push(level.difficulty as u8);

    let name_bytes = level.pattern_name.as_bytes();
    let name_len = name_bytes.len().min(255);
    buf.push(name_len as u8);
    buf.extend_from_slice(&name_bytes[..name_len]);

    buf.extend_from_slice(&(level.arrows.len() as u16).to_le_bytes());
    for arrow in &level.arrows {
        let (hr, hc) = arrow.path[0];
        buf.push(hr);
        buf.push(hc);
        let packed = (arrow.direction as u8 & 0x03)
            | ((arrow.mechanic as u8 & 0x03) << 2)
            | ((if arrow.is_part_of_pattern { 1 } else { 0 }) << 4);
        buf.push(packed);
        buf.push(arrow.color_group.unwrap_or(0xFF));

        let steps = arrow.path.len().saturating_sub(1).min(255);
        buf.push(steps as u8);
        for i in 0..steps {
            let dr = arrow.path[i + 1].0 as i32 - arrow.path[i].0 as i32;
            let dc = arrow.path[i + 1].1 as i32 - arrow.path[i].1 as i32;
            let code = if dr == -1 {
                0
            } else if dr == 1 {
                1
            } else if dc == -1 {
                2
            } else {
                3
            };
            buf.push(code);
        }
    }

    buf.extend_from_slice(&(level.solution_order.len() as u16).to_le_bytes());
    for &idx in &level.solution_order {
        buf.push(idx.min(255) as u8);
    }

    let gs = level.grid_size as usize;
    let mask_bit_count = gs * gs;
    let mask_byte_count = (mask_bit_count + 7) / 8;
    let mut mask_bytes = vec![0u8; mask_byte_count];
    for bit in 0..mask_bit_count.min(level.mask.len()) {
        if level.mask[bit] {
            mask_bytes[bit >> 3] |= 0x80 >> (bit & 7);
        }
    }
    buf.extend_from_slice(&mask_bytes);

    buf.extend_from_slice(&(level.orphan_dots.len() as u16).to_le_bytes());
    for dot in &level.orphan_dots {
        buf.push(dot.row);
        buf.push(dot.col);
        buf.push(dot.dot_type as u8);
    }

    buf
}
