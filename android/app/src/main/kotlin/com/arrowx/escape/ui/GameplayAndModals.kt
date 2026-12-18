package com.arrowx.escape.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.runtime.withFrameNanos
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.HelpOutline
import androidx.compose.material.icons.rounded.Backspace
import androidx.compose.material.icons.rounded.CenterFocusStrong
import androidx.compose.material.icons.rounded.DeleteForever
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.FavoriteBorder
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.HourglassBottom
import androidx.compose.material.icons.rounded.Lightbulb
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.MonetizationOn
import androidx.compose.material.icons.rounded.Navigation
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.SkipNext
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.Visibility
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.arrowx.escape.CompleteInfo
import com.arrowx.escape.EngineSnapshot
import com.arrowx.escape.SessionSnapshot
import kotlin.math.roundToInt

@Composable
fun PlayingHudOverlay(
    snap: EngineSnapshot,
    sess: SessionSnapshot,
    onPause: () -> Unit,
    onUseHint: () -> Unit,
    onOpenSettings: () -> Unit,
    onResetCamera: () -> Unit,
    onInsetsChanged: (topPx: Float, bottomPx: Float) -> Unit,
) {
    var topPx by remember { mutableFloatStateOf(220f) }
    var bottomPx by remember { mutableFloatStateOf(72f) }
    val density = LocalDensity.current.density

    Box(modifier = Modifier.fillMaxSize()) {
        // Brief red flash when tapping a blocked arrow
        if (sess.wrongFlash) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .border(5.dp, BrandColors.Red.copy(alpha = 0.6f))
            )
        }

        // Top HUD container
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .onGloballyPositioned { coords ->
                    val h = coords.size.height.toFloat()
                    if (h != topPx) {
                        topPx = h
                        onInsetsChanged(topPx, bottomPx)
                    }
                }
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0xEE120830), Color(0xCC120830), Color.Transparent)
                    )
                )
                .statusBarsPadding()
                .padding(horizontal = 14.dp, vertical = 8.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                PurpleCircleButton(icon = Icons.Rounded.Pause, size = 36.dp, onClick = onPause)

                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier.weight(1f).padding(horizontal = 6.dp),
                ) {
                    val title = when {
                        sess.isDaily -> "DAILY CHALLENGE"
                        sess.isSandbox -> "SANDBOX ${sess.gridSize}×${sess.gridSize}"
                        sess.levelType == "boss" -> "BOSS LVL ${sess.levelNumber}"
                        sess.levelType == "god" -> "GOD LVL ${sess.levelNumber}"
                        else -> "LEVEL ${sess.levelNumber}"
                    }
                    val titleCol = when (sess.levelType) {
                        "boss" -> Color(0xFFFF7979)
                        "god" -> BrandColors.GoldLight
                        else -> Color.White
                    }
                    Text(
                        text = title,
                        color = titleCol,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = if (sess.levelNumber >= 100_000L) 13.5.sp else 15.5.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(2.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        for (i in 0 until sess.maxGameplayLives) {
                            val alive = i < sess.gameplayLives
                            Icon(
                                imageVector = if (alive) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
                                contentDescription = null,
                                tint = if (alive) Color(0xFFFF3366) else Color(0xFF5A457D),
                                modifier = Modifier.size(14.dp),
                            )
                        }
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    PurpleCircleButton(
                        icon = Icons.Rounded.Lightbulb,
                        size = 36.dp,
                        badgeCount = snap.hints,
                        onClick = onUseHint,
                    )
                    PurpleCircleButton(
                        icon = Icons.Rounded.Settings,
                        size = 36.dp,
                        onClick = onOpenSettings,
                    )
                }
            }

            if (sess.totalTimeSec > 0) {
                val low = sess.timeRemainingSec <= 15
                val tCol = if (low) BrandColors.Red else BrandColors.GoldLight
                Spacer(Modifier.height(3.dp))
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = BrandColors.Surface.copy(alpha = 0.9f),
                    border = BorderStroke(1.2.dp, if (low) BrandColors.Red else BrandColors.SurfaceLight),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Rounded.HourglassBottom, null, tint = tCol, modifier = Modifier.size(12.dp))
                        Spacer(Modifier.width(4.dp))
                        Text(
                            text = formatCountdown(sess.timeRemainingSec.toLong()),
                            color = tCol,
                            fontFamily = AppFont,
                            fontWeight = FontWeight.ExtraBold,
                            fontSize = 11.5.sp,
                        )
                    }
                }
            }

            Spacer(Modifier.height(6.dp))
            WavyProgressBar(
                progress = sess.clearFraction,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 4.dp),
            )
        }

        // Hovering pills below top HUD (never resize topPx -> zero board zoom bounce!)
        Column(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .padding(top = with(LocalDensity.current) { topPx.toDp() } + 4.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            if (sess.streak >= 2) {
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = Color(0xD8241046),
                    border = BorderStroke(1.2.dp, BrandColors.GoldLight.copy(alpha = 0.85f)),
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 10.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(Icons.Rounded.LocalFireDepartment, null, tint = BrandColors.GoldLight, modifier = Modifier.size(12.dp))
                        Spacer(Modifier.width(3.dp))
                        Text(
                            text = "STREAK ×${sess.streak}",
                            color = BrandColors.GoldLight,
                            fontFamily = AppFont,
                            fontWeight = FontWeight.ExtraBold,
                            fontSize = 10.5.sp,
                        )
                    }
                }
            }
            if (sess.previewActive) {
                val col = if (sess.previewBlocked) BrandColors.Red else BrandColors.GreenTop
                Surface(
                    shape = RoundedCornerShape(12.dp),
                    color = Color(0xD815092E),
                    border = BorderStroke(1.2.dp, col),
                ) {
                    Text(
                        text = if (sess.previewBlocked) "PATH BLOCKED" else "EXIT CLEAR",
                        color = col,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 11.sp,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 3.dp),
                    )
                }
            }
        }

        // Bottom Zoom Pill (right side; leaves center untouched for taps)
        Box(
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .onGloballyPositioned { coords ->
                    val h = (coords.size.height.toFloat() + 12f * density).coerceAtLeast(56f * density)
                    if (h != bottomPx) {
                        bottomPx = h
                        onInsetsChanged(topPx, bottomPx)
                    }
                }
                .navigationBarsPadding()
                .padding(end = 14.dp, bottom = 12.dp),
        ) {
            Surface(
                modifier = Modifier
                    .clip(RoundedCornerShape(14.dp))
                    .clickable(onClick = onResetCamera),
                shape = RoundedCornerShape(14.dp),
                color = BrandColors.Surface.copy(alpha = 0.9f),
                border = BorderStroke(1.2.dp, BrandColors.SurfaceLight),
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Rounded.CenterFocusStrong, null, tint = Color.White, modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(5.dp))
                    Text(
                        text = "%.1fx".format(sess.zoom),
                        color = Color.White,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 12.sp,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        }
    }
}

@Composable
fun FpsBadgeOverlay(snap: EngineSnapshot, inGame: Boolean) {
    if (!snap.showFps) return
    val col = when {
        snap.fps >= 55 -> BrandColors.GreenTop
        snap.fps >= 35 -> BrandColors.Gold
        else -> BrandColors.Red
    }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .then(
                if (inGame) {
                    Modifier
                        .navigationBarsPadding()
                        .padding(start = 12.dp, bottom = 12.dp)
                } else {
                    Modifier
                        .statusBarsPadding()
                        .padding(top = 52.dp)
                }
            ),
        contentAlignment = if (inGame) Alignment.BottomStart else Alignment.TopCenter,
    ) {
        Surface(
            shape = RoundedCornerShape(10.dp),
            color = Color(0xD20C061C),
            border = BorderStroke(1.dp, Color.White.copy(alpha = 0.2f)),
        ) {
            Text(
                text = "${snap.fps} FPS | %.1fms (max %.1fms)".format(snap.frameMs, snap.worstFrameMs),
                color = col,
                fontFamily = AppFont,
                fontWeight = FontWeight.Bold,
                fontSize = 11.sp,
                maxLines = 1,
                softWrap = false,
                modifier = Modifier.padding(horizontal = 10.dp, vertical = 5.dp),
            )
        }
    }
}

@Composable
fun ToastOverlay(msg: String?) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .navigationBarsPadding()
            .padding(bottom = 72.dp),
        contentAlignment = Alignment.BottomCenter,
    ) {
        AnimatedVisibility(visible = msg != null, enter = fadeIn(), exit = fadeOut()) {
            if (msg != null) {
                Surface(
                    shape = RoundedCornerShape(16.dp),
                    color = Color(0xEB1E0E3C),
                    border = BorderStroke(1.4.dp, BrandColors.Gold),
                    shadowElevation = 8.dp,
                ) {
                    Text(
                        text = msg,
                        color = Color.White,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.Bold,
                        fontSize = 13.sp,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 9.dp),
                    )
                }
            }
        }
    }
}

@Composable
fun SettingsDialog(
    snap: EngineSnapshot,
    inGame: Boolean,
    onSetSetting: (String, Int) -> Unit,
    onOpenHowToPlay: () -> Unit,
    onRestartLevel: () -> Unit,
    onExitLevel: () -> Unit,
    onRequestReset: () -> Unit,
    onClose: () -> Unit,
) {
    CreamRibbonModal(title = "SETTINGS", onDismiss = onClose, bannerWidth = 190.dp) {
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            CreamToggleCard("Sound Effects", snap.soundEnabled) {
                onSetSetting("sound", if (it) 1 else 0)
            }
            CreamToggleCard("Music", snap.musicEnabled) {
                onSetSetting("music", if (it) 1 else 0)
            }
            CreamToggleCard("Haptic Feedback", snap.vibrationEnabled) {
                onSetSetting("vibration", if (it) 1 else 0)
            }
            if (!inGame) {
                CreamToggleCard("Time Limit (Later Levels)", snap.timeLimitEnabled) {
                    onSetSetting("time_limit", if (it) 1 else 0)
                }
                CreamToggleCard("Show Framerate (FPS)", snap.showFps) {
                    onSetSetting("show_fps", if (it) 1 else 0)
                }
            }

            // Arrow Exit Speed selector
            val speeds = listOf("Slow", "Normal", "Fast")
            val selIdx = snap.arrowSpeedIndex.coerceIn(0, 2)
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(12.dp),
                color = BrandColors.CreamInner,
                border = BorderStroke(1.2.dp, BrandColors.CreamBorder),
            ) {
                Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        Text("Arrow Exit Speed", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                        Text(speeds[selIdx], color = Color(0xFF7E38E6), fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 12.sp)
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        speeds.forEachIndexed { i, lbl ->
                            val active = i == selIdx
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(30.dp)
                                    .clip(RoundedCornerShape(9.dp))
                                    .then(
                                        if (active) Modifier.background(Brush.verticalGradient(listOf(Color(0xFF8F46E8), Color(0xFF6C28C7))))
                                        else Modifier.background(BrandColors.CreamInner).border(1.2.dp, BrandColors.CreamBorder, RoundedCornerShape(9.dp))
                                    )
                                    .clickable { onSetSetting("arrow_speed", i) },
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = lbl,
                                    color = if (active) Color.White else BrandColors.TextDark,
                                    fontFamily = AppFont,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = 11.5.sp,
                                )
                            }
                        }
                    }
                }
            }

            if (inGame) {
                CreamActionCard(Icons.Rounded.Refresh, "Restart Level", onClick = onRestartLevel)
                CreamActionCard(Icons.Rounded.Home, "Exit to Main Menu", onClick = onExitLevel)
            } else {
                CreamActionCard(Icons.AutoMirrored.Rounded.HelpOutline, "How to Play", onClick = onOpenHowToPlay)
                CreamActionCard(
                    icon = Icons.Rounded.DeleteForever,
                    label = "Reset Progress",
                    onClick = onRequestReset,
                    tint = BrandColors.Red,
                    borderColor = Color(0xFFFFD4D4),
                    bgColor = Color(0xFFFFF7F7),
                )
            }
        }

        Spacer(Modifier.height(12.dp))
        PurplePillButton("CLOSE", onClick = onClose, modifier = Modifier.fillMaxWidth())
    }
}

@Composable
fun ShopDialog(
    snap: EngineSnapshot,
    initialTab: Int,
    onEquipSkin: (String) -> Unit,
    onPurchaseItem: (Int) -> Unit,
    onClose: () -> Unit,
) {
    var tab by remember(initialTab) { mutableIntStateOf(initialTab) }

    CreamRibbonModal(title = "SHOP", onDismiss = onClose, bannerWidth = 185.dp) {
        // Status row
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(14.dp),
            color = BrandColors.CreamInner,
            border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Favorite, null, tint = BrandColors.HeartRed, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(4.dp))
                    Text("${snap.lives}/${snap.maxLives}", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.sp)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.MonetizationOn, null, tint = BrandColors.Gold, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(4.dp))
                    Text(formatNumber(snap.coins), color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.sp)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Lightbulb, null, tint = Color(0xFF7E38E6), modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(4.dp))
                    Text("${snap.hints} Hints", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.sp)
                }
            }
        }

        if (snap.hasUnclaimedDailyCoin) {
            Spacer(Modifier.height(8.dp))
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(14.dp),
                color = BrandColors.CreamInner,
                border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.MonetizationOn, null, tint = BrandColors.Gold, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(6.dp))
                        Text("Daily Free Coins", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                    }
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color(0xFF00A85A))
                            .clickable { onPurchaseItem(1) }
                            .padding(horizontal = 10.dp, vertical = 5.dp),
                    ) {
                        Text("CLAIM +20", color = Color.White, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 11.5.sp)
                    }
                }
            }
        }

        Spacer(Modifier.height(8.dp))

        // 3 Pill Tabs
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(0 to "SKINS", 1 to "COINS", 2 to "BOOSTS").forEach { (idx, lbl) ->
                val sel = tab == idx
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(36.dp)
                        .clip(RoundedCornerShape(18.dp))
                        .then(
                            if (sel) Modifier.background(Brush.verticalGradient(listOf(Color(0xFF8F46E8), Color(0xFF6C28C7))))
                            else Modifier.background(BrandColors.CreamInner).border(1.3.dp, BrandColors.CreamBorder, RoundedCornerShape(18.dp))
                        )
                        .clickable { tab = idx },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(lbl, color = if (sel) Color.White else BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 12.sp)
                }
            }
        }

        Spacer(Modifier.height(10.dp))

        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            when (tab) {
                0 -> {
                    val skins = listOf(
                        Triple("classic", "Classic", "Clean rounded arrows with crisp chevron heads."),
                        Triple("rainbow", "Rainbow", "Vibrant full-spectrum colors across every arrow."),
                        Triple("liquid_neon", "Neon Flow", "Crimson neon glow with animated liquid pulse."),
                        Triple("cyber_cyan", "Cyber Pulse", "Electric cyan glow with plasma pulse streaks."),
                        Triple("royal_gold", "Royal Gold", "Burnished gold finish with sunlit champagne trim."),
                        Triple("emerald_venom", "Emerald Venom", "Toxic emerald neon with flowing lime energy."),
                        Triple("pastel_pop", "Candy Pastel", "Soft macaron pastel shades with crisp outlines."),
                    )
                    val accents = listOf(
                        Color(0xFF8F46E8),
                        Color(0xFF00BFA5),
                        Color(0xFFFF1744),
                        Color(0xFF00D8FF),
                        Color(0xFFF5A623),
                        Color(0xFF2ED573),
                        Color(0xFFFF80AB),
                    )
                    val trails = listOf(
                        "Trail: Smooth Streak",
                        "Trail: Color Spectrum",
                        "Trail: Liquid Halo",
                        "Trail: Cyber Neon Flow",
                        "Trail: Golden Sheen",
                        "Trail: Venom Pulse",
                        "Trail: Soft Macaron",
                    )

                    skins.forEachIndexed { idx, (id, title, desc) ->
                        val active = snap.equippedSkin == id
                        Surface(
                            modifier = Modifier.fillMaxWidth(),
                            shape = RoundedCornerShape(14.dp),
                            color = BrandColors.CreamInner,
                            border = BorderStroke(if (active) 2.dp else 1.2.dp, if (active) BrandColors.TealPlus else BrandColors.CreamBorder),
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween,
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(28.dp)
                                        .clip(CircleShape)
                                        .background(accents[idx])
                                        .border(1.5.dp, Color.White, CircleShape)
                                )
                                Spacer(Modifier.width(9.dp))
                                Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(title, color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.5.sp)
                                        if (active) {
                                            Spacer(Modifier.width(6.dp))
                                            Box(
                                                modifier = Modifier
                                                    .clip(RoundedCornerShape(6.dp))
                                                    .background(Color(0xFF00C853))
                                                    .padding(horizontal = 5.dp, vertical = 1.dp),
                                            ) {
                                                Text("ACTIVE", color = Color.White, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 8.5.sp)
                                            }
                                        }
                                    }
                                    Text(trails[idx], color = accents[idx], fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 10.5.sp)
                                    Text(desc, color = BrandColors.TextSubDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 10.sp, lineHeight = 13.sp)
                                }

                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(12.dp))
                                        .then(
                                            if (active) Modifier.background(Color(0xFF828A94))
                                            else Modifier.background(Brush.verticalGradient(listOf(Color(0xFF8F46E8), Color(0xFF6C28C7))))
                                        )
                                        .clickable(enabled = !active) { onEquipSkin(id) }
                                        .padding(horizontal = 12.dp, vertical = 10.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(if (active) "EQUIPPED" else "EQUIP", color = Color.White, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 11.5.sp)
                                }
                            }
                        }
                    }
                }
                1 -> {
                    Text("COINS ARE EARNED BY CLEARING LEVELS", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 12.sp)
                    Text(
                        "Complete Normal, Boss, and God stages to earn coin rewards, or claim your daily bonus above!",
                        color = BrandColors.TextSubDark,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.Bold,
                        fontSize = 12.5.sp,
                        lineHeight = 18.sp,
                    )
                }
                else -> {
                    Text("REFILL LIVES & GET HINTS", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 12.sp)
                    StoreItemRow(Icons.Rounded.Favorite, BrandColors.HeartRed, "Full Lives Refill", "Restore 5 maximum hearts", "250") { onPurchaseItem(2) }
                    StoreItemRow(Icons.Rounded.Favorite, BrandColors.HeartRed, "Single Heart", "Add +1 heart right now", "80") { onPurchaseItem(3) }
                    StoreItemRow(Icons.Rounded.Lightbulb, Color(0xFF7E38E6), "Single Hint", "Highlight a safe arrow", "100") { onPurchaseItem(4) }
                    StoreItemRow(Icons.Rounded.Lightbulb, Color(0xFF7E38E6), "3 Hints Pack", "Best value hint bundle", "250") { onPurchaseItem(5) }
                }
            }
        }

        Spacer(Modifier.height(12.dp))
        PurplePillButton("CLOSE", onClick = onClose, modifier = Modifier.fillMaxWidth())
    }
}

@Composable
private fun StoreItemRow(
    icon: ImageVector,
    iconTint: Color,
    title: String,
    subtitle: String,
    price: String,
    onBuy: () -> Unit,
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = BrandColors.CreamInner,
        border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(modifier = Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                Icon(icon, null, tint = iconTint, modifier = Modifier.size(22.dp))
                Spacer(Modifier.width(10.dp))
                Column {
                    Text(title, color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.sp)
                    Text(subtitle, color = BrandColors.TextSubDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 11.sp)
                }
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(12.dp))
                    .background(Brush.verticalGradient(listOf(BrandColors.GoldBtnTop, BrandColors.GoldBtnBot)))
                    .clickable(onClick = onBuy)
                    .padding(horizontal = 12.dp, vertical = 7.dp),
            ) {
                Text("$price c", color = BrandColors.GoldTextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 12.sp)
            }
        }
    }
}

@Composable
fun HowToPlayDialog(onClose: () -> Unit) {
    CreamRibbonModal(title = "HOW TO PLAY", onDismiss = onClose, bannerWidth = 205.dp) {
        Text(
            text = "Master the arrows & mechanics",
            color = BrandColors.TextSubDark,
            fontFamily = AppFont,
            fontWeight = FontWeight.Bold,
            fontSize = 12.5.sp,
            modifier = Modifier.align(Alignment.CenterHorizontally),
        )
        Spacer(Modifier.height(10.dp))

        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            HowToCard(Color(0xFFE8D7FF), Icons.Rounded.Navigation, Color(0xFF7E38E6), "Tap Clear Arrows", "Arrows fly straight in the direction they point. Tap an arrow only when its path is unblocked!")
            HowToCard(Color(0xFFFFE0E0), Icons.Rounded.Shield, BrandColors.Red, "3 In-Level Shields", "Tapping a blocked arrow costs 1 shield. Clear the board before running out!")
            HowToCard(Color(0xFFFFDEE6), Icons.Rounded.Favorite, BrandColors.HeartRed, "Universal Hearts", "5 Max Hearts regenerate every 10 minutes. Long-press any arrow to preview its exit path!")
            HowToCard(Color(0xFFFFF0C7), Icons.Rounded.Star, BrandColors.Gold, "Coins & Rewards", "Earn coins by completing levels to refill hearts or buy hints in the Shop!")
        }

        Spacer(Modifier.height(12.dp))
        PurplePillButton("GOT IT, LET'S PLAY!", onClick = onClose, modifier = Modifier.fillMaxWidth())
    }
}

@Composable
private fun HowToCard(
    badgeBg: Color,
    icon: ImageVector,
    iconTint: Color,
    title: String,
    desc: String,
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(14.dp),
        color = BrandColors.CreamInner,
        border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
    ) {
        Row(modifier = Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(
                modifier = Modifier
                    .size(38.dp)
                    .clip(CircleShape)
                    .background(badgeBg),
                contentAlignment = Alignment.Center,
            ) {
                Icon(icon, null, tint = iconTint, modifier = Modifier.size(20.dp))
            }
            Spacer(Modifier.width(10.dp))
            Column(modifier = Modifier.weight(1f)) {
                Text(title, color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.sp)
                Text(desc, color = BrandColors.TextSubDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 11.sp, lineHeight = 15.sp)
            }
        }
    }
}

@Composable
fun LevelCompleteDialog(
    info: CompleteInfo,
    onNextLevel: () -> Unit,
    onReplay: () -> Unit,
    onMenu: () -> Unit,
) {
    val title = when {
        info.isDaily -> "DAILY CLEARED!"
        info.isSandbox -> "SANDBOX CLEARED!"
        info.levelType == "boss" -> "BOSS DEFEATED!"
        info.levelType == "god" -> "GOD ASCENDED!"
        else -> "LEVEL ${info.levelNumber} CLEARED!"
    }
    CreamRibbonModal(title = title, bannerWidth = 225.dp) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.Center,
        ) {
            for (s in 1..3) {
                Icon(
                    imageVector = if (s <= info.stars) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                    contentDescription = null,
                    tint = if (s <= info.stars) BrandColors.Gold else BrandColors.CreamBorder,
                    modifier = Modifier.size(44.dp),
                )
            }
        }
        Spacer(Modifier.height(10.dp))

        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(14.dp),
            color = BrandColors.CreamInner,
            border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
        ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                StatRow("Moves Used", "${info.movesUsed}")
                StatRow("Max Streak", "${info.maxStreak}")
                StatRow("Coins Earned", "+${info.reward}")
            }
        }

        Spacer(Modifier.height(14.dp))
        if (!info.isDaily && !info.isSandbox) {
            PurplePillButton(
                label = "NEXT LEVEL",
                topColor = BrandColors.GreenTop,
                botColor = BrandColors.GreenBot,
                icon = Icons.Rounded.SkipNext,
                onClick = onNextLevel,
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
        }
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PurplePillButton("REPLAY", onClick = onReplay, height = 40.dp, icon = Icons.Rounded.Refresh, modifier = Modifier.weight(1f))
            PurplePillButton(
                "MENU",
                onClick = onMenu,
                height = 40.dp,
                topColor = BrandColors.SurfaceLight,
                botColor = BrandColors.PurpleDark,
                icon = Icons.Rounded.Home,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

private class ConfettiPiece(
    var xNorm: Float,
    var yNorm: Float,
    var vx: Float,
    var vy: Float,
    var angle: Float,
    var spin: Float,
    val wDp: Float,
    val hDp: Float,
    val color: Color,
    val wobblePhase: Float,
)

@Composable
fun ConfettiOverlay() {
    val palette = remember {
        listOf(
            Color(0xFFFFD15C),
            Color(0xFF2ED573),
            Color(0xFF9E54FF),
            Color(0xFF00E5FF),
            Color(0xFFFF496B),
            Color(0xFFFF8B00),
            Color(0xFFFFFFFF),
        )
    }
    val pieces = remember {
        val rng = Random(System.nanoTime())
        List(84) { i ->
            val fromLeft = i % 2 == 0
            ConfettiPiece(
                xNorm = if (fromLeft) 0.12f + rng.nextFloat() * 0.28f else 0.60f + rng.nextFloat() * 0.28f,
                yNorm = 0.08f + rng.nextFloat() * 0.18f,
                vx = (if (fromLeft) 0.14f else -0.14f) + (rng.nextFloat() - 0.5f) * 0.45f,
                vy = -0.35f - rng.nextFloat() * 0.45f,
                angle = rng.nextFloat() * 360f,
                spin = (rng.nextFloat() - 0.5f) * 420f,
                wDp = 5f + rng.nextFloat() * 5f,
                hDp = 8f + rng.nextFloat() * 7f,
                color = palette[i % palette.size],
                wobblePhase = rng.nextFloat() * 6.28f,
            )
        }
    }
    var elapsed by remember { mutableFloatStateOf(0f) }

    androidx.compose.runtime.LaunchedEffect(Unit) {
        var lastNs = withFrameNanos { it }
        while (elapsed < 3.6f) {
            val nowNs = withFrameNanos { it }
            val dt = ((nowNs - lastNs) / 1_000_000_000f).coerceIn(0f, 0.04f)
            lastNs = nowNs
            elapsed += dt
            for (p in pieces) {
                p.vy += 0.85f * dt
                p.vx *= (1f - 0.45f * dt)
                p.xNorm += (p.vx + sin(elapsed * 5f + p.wobblePhase) * 0.06f) * dt
                p.yNorm += p.vy * dt
                p.angle += p.spin * dt
            }
        }
    }

    if (elapsed >= 3.6f) return
    val alpha = ((3.6f - elapsed) / 0.8f).coerceIn(0f, 1f)

    Canvas(modifier = Modifier.fillMaxSize()) {
        for (p in pieces) {
            val px = p.xNorm * size.width
            val py = p.yNorm * size.height
            if (py < -40f || py > size.height + 40f) continue
            val pw = p.wDp.dp.toPx()
            val ph = p.hDp.dp.toPx() * (0.4f + 0.6f * kotlin.math.abs(cos(elapsed * 6f + p.wobblePhase)))
            rotate(degrees = p.angle, pivot = Offset(px, py)) {
                drawRect(
                    color = p.color.copy(alpha = alpha),
                    topLeft = Offset(px - pw * 0.5f, py - ph * 0.5f),
                    size = Size(pw, ph),
                )
            }
        }
    }
}

@Composable
fun PauseDialog(
    onResume: () -> Unit,
    onRestart: () -> Unit,
    onMenu: () -> Unit,
) {
    CreamRibbonModal(
        title = "GAME PAUSED",
        onDismiss = onResume,
        bannerWidth = 190.dp,
    ) {
        Text(
            text = "Take a breather — your progress is safe.",
            color = BrandColors.TextSubDark,
            fontFamily = AppFont,
            fontWeight = FontWeight.Bold,
            fontSize = 12.5.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(14.dp))
        PurplePillButton(
            label = "RESUME",
            topColor = BrandColors.GreenTop,
            botColor = BrandColors.GreenBot,
            icon = Icons.Rounded.PlayArrow,
            onClick = onResume,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(8.dp))
        PurplePillButton(
            label = "RESTART LEVEL",
            icon = Icons.Rounded.Refresh,
            onClick = onRestart,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(8.dp))
        PurplePillButton(
            label = "MAIN MENU",
            topColor = BrandColors.SurfaceLight,
            botColor = BrandColors.PurpleDark,
            icon = Icons.Rounded.Home,
            onClick = onMenu,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun StatRow(label: String, value: String) {
    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label, color = BrandColors.TextSubDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 13.sp)
        Text(value, color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.ExtraBold, fontSize = 13.5.sp)
    }
}

@Composable
fun GameOverDialog(
    timeout: Boolean,
    coins: Int,
    onRevive: () -> Unit,
    onRetry: () -> Unit,
    onMenu: () -> Unit,
) {
    CreamRibbonModal(
        title = if (timeout) "TIME'S UP!" else "OUT OF SHIELDS",
        bannerWidth = 215.dp,
        ribTop = Color(0xFFE93B67),
        ribBot = Color(0xFFBA1C43),
        ribTail = Color(0xFF750E28),
    ) {
        Text(
            text = if (timeout) "Timer ran out! Spend 50 coins to add 60 seconds and keep going."
            else "You ran out of in-level shields! Revive with 50 coins or retry.",
            color = BrandColors.TextSubDark,
            fontFamily = AppFont,
            fontWeight = FontWeight.Bold,
            fontSize = 13.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(14.dp))
        if (coins >= 50) {
            PurplePillButton(
                label = "REVIVE (50 COINS)",
                topColor = BrandColors.GreenTop,
                botColor = BrandColors.GreenBot,
                icon = Icons.Rounded.Favorite,
                onClick = onRevive,
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
        }
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PurplePillButton("RETRY", onClick = onRetry, height = 40.dp, icon = Icons.Rounded.Refresh, modifier = Modifier.weight(1f))
            PurplePillButton(
                "MENU",
                onClick = onMenu,
                height = 40.dp,
                topColor = BrandColors.SurfaceLight,
                botColor = BrandColors.PurpleDark,
                icon = Icons.Rounded.Home,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

@Composable
fun DeadlockDialog(
    onUseHint: () -> Unit,
    onInspect: () -> Unit,
    onRestart: () -> Unit,
) {
    CreamRibbonModal(
        title = "NO MOVES LEFT",
        bannerWidth = 210.dp,
        ribTop = Color(0xFFE93B67),
        ribBot = Color(0xFFBA1C43),
        ribTail = Color(0xFF750E28),
    ) {
        Text(
            text = "All remaining arrows are blocking each other or trapped!",
            color = BrandColors.TextSubDark,
            fontFamily = AppFont,
            fontWeight = FontWeight.Bold,
            fontSize = 13.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(14.dp))
        PurplePillButton("USE HINT", onClick = onUseHint, icon = Icons.Rounded.Lightbulb, modifier = Modifier.fillMaxWidth())
        Spacer(Modifier.height(8.dp))
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PurplePillButton(
                "INSPECT",
                onClick = onInspect,
                height = 40.dp,
                topColor = BrandColors.SurfaceLight,
                botColor = BrandColors.PurpleDark,
                icon = Icons.Rounded.Visibility,
                modifier = Modifier.weight(1f),
            )
            PurplePillButton(
                "RESTART",
                onClick = onRestart,
                height = 40.dp,
                topColor = Color(0xFFE93B67),
                botColor = Color(0xFFBA1C43),
                icon = Icons.Rounded.Refresh,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

@Composable
fun HeartRequiredDialog(
    snap: EngineSnapshot,
    onBuyHeart: () -> Unit,
    onClose: () -> Unit,
) {
    CreamRibbonModal(
        title = "OUT OF HEARTS",
        onDismiss = onClose,
        bannerWidth = 210.dp,
        ribTop = Color(0xFFE93B67),
        ribBot = Color(0xFFBA1C43),
        ribTail = Color(0xFF750E28),
    ) {
        Text(
            text = if (snap.heartRegenSecs > 0)
                "Next heart in ${formatCountdown(snap.heartRegenSecs)}"
            else
                "Wait for hearts to regenerate or refill in Shop.",
            color = BrandColors.TextDark,
            fontFamily = AppFont,
            fontWeight = FontWeight.ExtraBold,
            fontSize = 14.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(14.dp))
        PurplePillButton(
            label = "BUY 1 HEART (80 COINS)",
            topColor = BrandColors.GreenTop,
            botColor = BrandColors.GreenBot,
            onClick = onBuyHeart,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(8.dp))
        PurplePillButton("CLOSE", onClick = onClose, height = 42.dp, modifier = Modifier.fillMaxWidth())
    }
}

@Composable
fun ConfirmRibbonDialog(
    title: String,
    message: String,
    confirmLabel: String,
    destructive: Boolean,
    onConfirm: () -> Unit,
    onCancel: () -> Unit,
) {
    CreamRibbonModal(
        title = title,
        onDismiss = onCancel,
        bannerWidth = 215.dp,
        ribTop = if (destructive) Color(0xFFE93B67) else BrandColors.PurpleRibTop,
        ribBot = if (destructive) Color(0xFFBA1C43) else BrandColors.PurpleRibBot,
        ribTail = if (destructive) Color(0xFF750E28) else BrandColors.PurpleRibTail,
    ) {
        Text(
            text = message,
            color = BrandColors.TextSubDark,
            fontFamily = AppFont,
            fontWeight = FontWeight.Bold,
            fontSize = 13.5.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(Modifier.height(14.dp))
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PurplePillButton(
                "CANCEL",
                onClick = onCancel,
                height = 42.dp,
                topColor = BrandColors.SurfaceLight,
                botColor = BrandColors.PurpleDark,
                modifier = Modifier.weight(1f),
            )
            PurplePillButton(
                confirmLabel,
                onClick = onConfirm,
                height = 42.dp,
                topColor = if (destructive) BrandColors.Red else BrandColors.GreenTop,
                botColor = if (destructive) Color(0xFFC0392B) else BrandColors.GreenBot,
                modifier = Modifier.weight(1f),
            )
        }
    }
}

@Composable
fun DevMenuDialog(
    snap: EngineSnapshot,
    onUnlockPin: (String) -> Unit,
    onToggleDemo: (Boolean) -> Unit,
    onDevAction: (Int, Long) -> Unit,
    onPlayLevel: (Long) -> Unit,
    onLaunchSandbox: (Long, Int) -> Unit,
    onClose: () -> Unit,
) {
    var pinInput by remember { mutableStateOf("") }
    var sandboxSize by remember { mutableFloatStateOf(20f) }
    var jumpLevelText by remember { mutableStateOf(snap.currentLevel.toString()) }
    var sandboxLevelText by remember { mutableStateOf(snap.currentLevel.coerceAtLeast(4L).toString()) }

    CreamRibbonModal(title = "DEV MENU", onDismiss = onClose, bannerWidth = 190.dp) {
        if (!snap.devUnlocked) {
            Text(
                text = "PIN: ${"*".repeat(pinInput.length)}",
                color = BrandColors.TextDark,
                fontFamily = AppFont,
                fontWeight = FontWeight.ExtraBold,
                fontSize = 18.sp,
                modifier = Modifier.align(Alignment.CenterHorizontally),
            )
            Spacer(Modifier.height(10.dp))
            val rows = listOf(listOf(1, 2, 3), listOf(4, 5, 6), listOf(7, 8, 9))
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                rows.forEach { row ->
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        row.forEach { d ->
                            PurplePillButton(
                                label = d.toString(),
                                height = 38.dp,
                                onClick = {
                                    pinInput += d.toString()
                                    if (pinInput.length == 6) {
                                        onUnlockPin(pinInput)
                                        pinInput = ""
                                    }
                                },
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    PurplePillButton(
                        "CLR",
                        height = 38.dp,
                        topColor = BrandColors.Red,
                        botColor = Color(0xFFB03A2E),
                        onClick = { pinInput = "" },
                        modifier = Modifier.weight(1f),
                    )
                    PurplePillButton(
                        "0",
                        height = 38.dp,
                        onClick = {
                            pinInput += "0"
                            if (pinInput.length == 6) {
                                onUnlockPin(pinInput)
                                pinInput = ""
                            }
                        },
                        modifier = Modifier.weight(1f),
                    )
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(38.dp)
                            .clip(RoundedCornerShape(19.dp))
                            .background(BrandColors.CreamBorder)
                            .clickable { if (pinInput.isNotEmpty()) pinInput = pinInput.dropLast(1) },
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(Icons.Rounded.Backspace, null, tint = BrandColors.TextDark, modifier = Modifier.size(18.dp))
                    }
                }
            }
        } else {
            Column(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                CreamToggleCard("Demo Mode (Infinite Hearts + All Unlocked)", snap.demoMode, onToggleDemo)

                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(14.dp),
                    color = BrandColors.CreamInner,
                    border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
                ) {
                    Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Play Any Level (generates >500 on fly)", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 12.5.sp)
                        OutlinedTextField(
                            value = jumpLevelText,
                            onValueChange = { s -> jumpLevelText = s.filter { it.isDigit() }.take(15) },
                            singleLine = true,
                            label = { Text("Level number", fontSize = 11.sp) },
                            placeholder = { Text("e.g. 999999999", fontSize = 12.sp) },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedTextColor = BrandColors.TextDark,
                                unfocusedTextColor = BrandColors.TextDark,
                                focusedBorderColor = BrandColors.Purple,
                                unfocusedBorderColor = BrandColors.CreamBorder,
                            ),
                            modifier = Modifier.fillMaxWidth(),
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            val parsed = jumpLevelText.toLongOrNull()?.coerceAtLeast(1L)
                            PurplePillButton(
                                "PLAY LEVEL",
                                height = 36.dp,
                                topColor = BrandColors.GreenTop,
                                botColor = BrandColors.GreenBot,
                                onClick = { if (parsed != null) onPlayLevel(parsed) },
                                modifier = Modifier.weight(1f),
                            )
                            PurplePillButton(
                                "UNLOCK TO",
                                height = 36.dp,
                                onClick = { if (parsed != null) onDevAction(1, parsed) },
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }

                Surface(
                    modifier = Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(14.dp),
                    color = BrandColors.CreamInner,
                    border = BorderStroke(1.3.dp, BrandColors.CreamBorder),
                ) {
                    Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        OutlinedTextField(
                            value = sandboxLevelText,
                            onValueChange = { s -> sandboxLevelText = s.filter { it.isDigit() }.take(15) },
                            singleLine = true,
                            label = { Text("Sandbox level (4+)") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedTextColor = BrandColors.TextDark,
                                unfocusedTextColor = BrandColors.TextDark,
                                focusedBorderColor = BrandColors.Purple,
                                unfocusedBorderColor = BrandColors.CreamBorder,
                            ),
                            modifier = Modifier.fillMaxWidth(),
                        )
                        Text("Board Size: ${sandboxSize.roundToInt()}×${sandboxSize.roundToInt()}", color = BrandColors.TextDark, fontFamily = AppFont, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                        Slider(
                            value = sandboxSize,
                            onValueChange = { sandboxSize = it },
                            valueRange = 10f..40f,
                            colors = SliderDefaults.colors(thumbColor = BrandColors.Purple, activeTrackColor = BrandColors.Purple),
                        )
                        PurplePillButton(
                            "PLAY SANDBOX",
                            height = 36.dp,
                            topColor = BrandColors.GreenTop,
                            botColor = BrandColors.GreenBot,
                            onClick = {
                                val lvl = (sandboxLevelText.toLongOrNull() ?: 4L).coerceAtLeast(4L)
                                onLaunchSandbox(lvl, sandboxSize.roundToInt())
                            },
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }

                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PurplePillButton("+1000 COINS", height = 36.dp, onClick = { onDevAction(2, 1000L) }, modifier = Modifier.weight(1f))
                    PurplePillButton("+10 HINTS", height = 36.dp, onClick = { onDevAction(3, 10L) }, modifier = Modifier.weight(1f))
                }
                PurplePillButton("UNLOCK ALL 500", height = 36.dp, onClick = { onDevAction(4, 0L) }, modifier = Modifier.fillMaxWidth())
            }
        }

        Spacer(Modifier.height(10.dp))
        PurplePillButton("CLOSE", onClick = onClose, height = 42.dp, modifier = Modifier.fillMaxWidth())
    }
}
