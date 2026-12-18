package com.arrowx.escape.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Bolt
import androidx.compose.material.icons.rounded.CalendarMonth
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Favorite
import androidx.compose.material.icons.rounded.GridView
import androidx.compose.material.icons.rounded.HelpOutline
import androidx.compose.material.icons.rounded.LocalFireDepartment
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.MonetizationOn
import androidx.compose.material.icons.rounded.Palette
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.ShoppingCart
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarBorder
import androidx.compose.material.icons.rounded.VolumeOff
import androidx.compose.material.icons.rounded.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.arrowx.escape.EngineSnapshot

@Composable
fun MainMenuScreen(
    snap: EngineSnapshot,
    onPlayNow: () -> Unit,
    onOpenLevels: () -> Unit,
    onOpenDaily: () -> Unit,
    onOpenShop: (Int) -> Unit,
    onOpenSettings: () -> Unit,
    onOpenHowToPlay: () -> Unit,
    onOpenHeartDialog: () -> Unit,
    onToggleAudio: () -> Unit,
    onOpenDevMenu: () -> Unit,
) {
    var titleTaps by remember { mutableIntStateOf(0) }
    var lastTapMs by remember { mutableLongStateOf(0L) }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding(),
    ) {
        val compact = maxHeight < 650.dp
        val circleBtnSize = if (compact) 34.dp else 38.dp
        val bottomBtnSize = if (compact) 36.dp else 42.dp
        val titleSize = if (compact) 28.sp else 33.sp
        val playH = if (compact) 45.dp else 50.dp
        val actionH = if (compact) 38.dp else 42.dp
        val btnGap = if (compact) 6.dp else 9.dp

        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 16.dp, vertical = if (compact) 6.dp else 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            // Top Bar: Settings + Daily Calendar | Coins + Hearts
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    PurpleCircleButton(
                        icon = Icons.Rounded.Settings,
                        size = circleBtnSize,
                        onClick = onOpenSettings,
                    )
                    PurpleCircleButton(
                        icon = Icons.Rounded.CalendarMonth,
                        size = circleBtnSize,
                        pulseDot = !snap.dailyDoneToday,
                        onClick = onOpenDaily,
                    )
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(7.dp),
                ) {
                    ResourcePill(
                        icon = Icons.Rounded.MonetizationOn,
                        iconTint = BrandColors.Gold,
                        value = formatNumber(snap.coins),
                        borderColor = BrandColors.GoldDark,
                        onClick = { onOpenShop(1) },
                    )
                    ResourcePill(
                        icon = Icons.Rounded.Favorite,
                        iconTint = BrandColors.HeartRed,
                        value = "${snap.lives}/${snap.maxLives}",
                        borderColor = BrandColors.HeartBorder,
                        onClick = onOpenHeartDialog,
                    )
                }
            }

            Spacer(Modifier.weight(if (compact) 0.45f else 0.7f))

            // Hero Logo (5 quick taps opens Dev Menu)
            val titleSrc = remember { MutableInteractionSource() }
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.clickable(interactionSource = titleSrc, indication = null) {
                    val now = System.currentTimeMillis()
                    if (now - lastTapMs <= 1200L) {
                        titleTaps++
                        if (titleTaps >= 5) {
                            titleTaps = 0
                            onOpenDevMenu()
                        }
                    } else {
                        titleTaps = 1
                    }
                    lastTapMs = now
                },
            ) {
                Text(
                    text = "ARROW",
                    color = BrandColors.GoldLight,
                    fontFamily = AppFont,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = titleSize,
                    lineHeight = titleSize,
                    letterSpacing = 1.5.sp,
                )
                Text(
                    text = "AWAY",
                    color = Color.White,
                    fontFamily = AppFont,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = titleSize,
                    lineHeight = titleSize,
                    letterSpacing = 1.5.sp,
                )
            }

            if (snap.demoMode) {
                Spacer(Modifier.height(4.dp))
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color(0xFFE67E22))
                        .padding(horizontal = 10.dp, vertical = 2.dp),
                ) {
                    Text(
                        text = "DEMO MODE ACTIVE",
                        color = Color.White,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 10.5.sp,
                    )
                }
            }

            Spacer(Modifier.height(if (compact) 6.dp else 10.dp))

            RibbonHeader(
                title = "ARROW AWAY",
                bannerWidth = if (compact) 168.dp else 190.dp,
                height = if (compact) 30.dp else 34.dp,
                fontSize = if (compact) 12.5.sp else 14.sp,
            )

            Spacer(Modifier.weight(if (compact) 0.55f else 0.85f))

            // 4 Stacked Glossy 3D Buttons
            Column(
                modifier = Modifier
                    .widthIn(max = 310.dp)
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp),
                verticalArrangement = Arrangement.spacedBy(btnGap),
            ) {
                PlayNowButton(
                    currentLevel = snap.currentLevel,
                    height = playH,
                    onClick = onPlayNow,
                )

                ActionGameButton(
                    label = "ALL LEVELS",
                    leftIcon = Icons.Rounded.GridView,
                    rightIcon = Icons.Rounded.GridView,
                    topColor = Color(0xFF9E54FF),
                    botColor = Color(0xFF7825E6),
                    shadowColor = Color(0xFF5615B3),
                    textColor = Color.White,
                    height = actionH,
                    onClick = onOpenLevels,
                )

                ActionGameButton(
                    label = "SHOP",
                    leftIcon = Icons.Rounded.ShoppingCart,
                    rightIcon = Icons.Rounded.ShoppingCart,
                    topColor = BrandColors.GoldBtnTop,
                    botColor = BrandColors.GoldBtnBot,
                    shadowColor = BrandColors.GoldBtnShadow,
                    textColor = BrandColors.GoldTextDark,
                    height = actionH,
                    onClick = { onOpenShop(1) },
                )

                ActionGameButton(
                    label = "SKIN SHOWCASE",
                    leftIcon = Icons.Rounded.Palette,
                    rightIcon = Icons.Rounded.AutoAwesome,
                    topColor = Color(0xFF9E54FF),
                    botColor = Color(0xFF7825E6),
                    shadowColor = Color(0xFF5615B3),
                    textColor = Color.White,
                    height = actionH,
                    onClick = { onOpenShop(0) },
                )
            }

            Spacer(Modifier.weight(if (compact) 0.5f else 0.8f))

            // Bottom 4 Circular Purple Icon Buttons
            val audioOn = snap.soundEnabled || snap.musicEnabled
            Row(
                modifier = Modifier
                    .widthIn(max = 280.dp)
                    .fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                PurpleCircleButton(
                    icon = if (audioOn) Icons.Rounded.VolumeUp else Icons.Rounded.VolumeOff,
                    size = bottomBtnSize,
                    onClick = onToggleAudio,
                )
                PurpleCircleButton(
                    icon = Icons.Rounded.GridView,
                    size = bottomBtnSize,
                    onClick = onOpenLevels,
                )
                PurpleCircleButton(
                    icon = Icons.Rounded.ShoppingCart,
                    size = bottomBtnSize,
                    onClick = { onOpenShop(2) },
                )
                PurpleCircleButton(
                    icon = Icons.Rounded.HelpOutline,
                    size = bottomBtnSize,
                    onClick = onOpenHowToPlay,
                )
            }

            Spacer(Modifier.height(if (compact) 4.dp else 10.dp))
        }
    }
}

@Composable
fun LevelSelectScreen(
    snap: EngineSnapshot,
    onBack: () -> Unit,
    onSelectLevel: (Long) -> Unit,
    onOpenHeartDialog: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(listOf(BrandColors.BgTop, BrandColors.BgMid, BrandColors.BgBottom)))
            .statusBarsPadding()
            .navigationBarsPadding(),
    ) {
        // Header Bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                PurpleCircleButton(
                    icon = Icons.AutoMirrored.Rounded.ArrowBack,
                    size = 36.dp,
                    onClick = onBack,
                )
                Spacer(Modifier.width(10.dp))
                Text(
                    text = "ALL LEVELS",
                    color = BrandColors.Gold,
                    fontFamily = AppFont,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 17.sp,
                )
            }

            ResourcePill(
                icon = Icons.Rounded.Favorite,
                iconTint = BrandColors.HeartRed,
                value = "${snap.lives}/${snap.maxLives}",
                borderColor = BrandColors.HeartBorder,
                onClick = onOpenHeartDialog,
            )
        }

        // 5-Column Level Grid
        val totalShown = 500
        LazyVerticalGrid(
            columns = GridCells.Fixed(5),
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 4.dp, bottom = 18.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            items(totalShown, key = { it + 1 }) { idx ->
                val lvl = (idx + 1).toLong()
                val unlocked = snap.demoMode || lvl <= snap.highestUnlockedLevel
                val isCurrent = lvl == snap.currentLevel
                val stars = snap.levelStars.getOrElse(idx) { 0 }
                val cat = levelCategoryFor(lvl)

                val borderColor = when {
                    isCurrent -> BrandColors.PurpleBright
                    stars > 0 -> BrandColors.GreenTop
                    cat == LevelCategory.Boss && unlocked -> BrandColors.Red
                    cat == LevelCategory.God && unlocked -> BrandColors.Gold
                    unlocked -> BrandColors.SurfaceLight
                    else -> Color(0xFF281952)
                }

                val bgBrush = when {
                    isCurrent -> Brush.verticalGradient(listOf(Color(0xFF8F46E8), Color(0xFF5D21B5)))
                    !unlocked -> Brush.verticalGradient(listOf(Color(0xFF1D113D), Color(0xFF170D33)))
                    else -> Brush.verticalGradient(listOf(BrandColors.Surface, Color(0xFF21134A)))
                }

                Box(
                    modifier = Modifier
                        .aspectRatio(0.92f)
                        .clip(RoundedCornerShape(14.dp))
                        .background(bgBrush)
                        .border(if (isCurrent) 2.dp else 1.4.dp, borderColor, RoundedCornerShape(14.dp))
                        .clickable(enabled = unlocked) { onSelectLevel(lvl) }
                        .padding(vertical = 4.dp, horizontal = 2.dp),
                ) {
                    Column(
                        modifier = Modifier.fillMaxSize(),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.SpaceBetween,
                    ) {
                        // Category glyph
                        Box(modifier = Modifier.height(14.dp), contentAlignment = Alignment.Center) {
                            when (cat) {
                                LevelCategory.Boss -> Icon(Icons.Rounded.LocalFireDepartment, null, tint = BrandColors.Red, modifier = Modifier.size(13.dp))
                                LevelCategory.God -> Icon(Icons.Rounded.Bolt, null, tint = BrandColors.PurpleBright, modifier = Modifier.size(13.dp))
                                else -> {}
                            }
                        }

                        if (unlocked) {
                            Text(
                                text = lvl.toString(),
                                color = Color.White,
                                fontFamily = AppFont,
                                fontWeight = FontWeight.ExtraBold,
                                fontSize = if (lvl >= 100) 14.sp else 16.sp,
                            )
                            Row(horizontalArrangement = Arrangement.spacedBy(1.dp)) {
                                for (s in 1..3) {
                                    Icon(
                                        imageVector = if (s <= stars) Icons.Rounded.Star else Icons.Rounded.StarBorder,
                                        contentDescription = null,
                                        tint = if (s <= stars) BrandColors.Gold else BrandColors.TextMuted.copy(alpha = 0.55f),
                                        modifier = Modifier.size(10.dp),
                                    )
                                }
                            }
                        } else {
                            Icon(
                                imageVector = Icons.Rounded.Lock,
                                contentDescription = null,
                                tint = BrandColors.TextMuted.copy(alpha = 0.65f),
                                modifier = Modifier.size(17.dp),
                            )
                            Spacer(Modifier.height(10.dp))
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun DailyChallengeScreen(
    snap: EngineSnapshot,
    onBack: () -> Unit,
    onPlayDay: (Int) -> Unit,
    onClaimStreakReward: () -> Unit,
) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Brush.verticalGradient(listOf(BrandColors.BgTop, BrandColors.BgMid, BrandColors.BgBottom)))
            .statusBarsPadding()
            .navigationBarsPadding(),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            PurpleCircleButton(
                icon = Icons.AutoMirrored.Rounded.ArrowBack,
                size = 42.dp,
                onClick = onBack,
            )
            Spacer(Modifier.width(12.dp))
            Text(
                text = "DAILY CHALLENGE",
                color = Color.White,
                fontFamily = AppFont,
                fontWeight = FontWeight.ExtraBold,
                fontSize = 19.sp,
            )
        }

        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 4.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            // Streak & Daily Reward Banner
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(18.dp),
                color = BrandColors.Surface,
                border = BorderStroke(1.4.dp, BrandColors.SurfaceLight),
            ) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Rounded.LocalFireDepartment, null, tint = BrandColors.Gold, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(
                                text = "DAILY STREAK: ${snap.dailyChallengeStreak}",
                                color = BrandColors.GoldLight,
                                fontFamily = AppFont,
                                fontWeight = FontWeight.ExtraBold,
                                fontSize = 14.sp,
                            )
                        }
                        Text(
                            text = "Play Streak: Day ${snap.streakCycleDay}/7",
                            color = BrandColors.TextMuted,
                            fontFamily = AppFont,
                            fontWeight = FontWeight.Bold,
                            fontSize = 12.sp,
                        )
                    }

                    // 7-Day Cycle Pills
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        for (d in 1..7) {
                            val active = d <= snap.streakCycleDay
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(if (active) BrandColors.Purple else BrandColors.BgMid)
                                    .border(
                                        1.dp,
                                        if (d == snap.streakCycleDay) BrandColors.Gold else BrandColors.SurfaceLight,
                                        RoundedCornerShape(10.dp),
                                    )
                                    .padding(vertical = 6.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = "D$d",
                                    color = if (active) Color.White else BrandColors.TextMuted,
                                    fontFamily = AppFont,
                                    fontWeight = FontWeight.ExtraBold,
                                    fontSize = 11.sp,
                                )
                            }
                        }
                    }

                    if (snap.hasUnclaimedStreakReward) {
                        PurplePillButton(
                            label = "CLAIM DAY ${snap.streakCycleDay} (+${snap.streakRewardCoins} COINS)",
                            height = 42.dp,
                            topColor = BrandColors.GreenTop,
                            botColor = BrandColors.GreenBot,
                            onClick = onClaimStreakReward,
                            modifier = Modifier.fillMaxWidth(),
                        )
                    }
                }
            }

            // Month Calendar Card
            Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(18.dp),
                color = BrandColors.Surface,
                border = BorderStroke(1.4.dp, BrandColors.SurfaceLight),
            ) {
                Column(modifier = Modifier.padding(14.dp)) {
                    Text(
                        text = "${snap.calendar.monthLabel.uppercase()} ${snap.calendar.year}",
                        color = BrandColors.GoldLight,
                        fontFamily = AppFont,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 15.sp,
                    )
                    Spacer(Modifier.height(10.dp))

                    val weekHeaders = listOf("M", "T", "W", "T", "F", "S", "S")
                    Row(modifier = Modifier.fillMaxWidth()) {
                        weekHeaders.forEach { lbl ->
                            Text(
                                text = lbl,
                                color = BrandColors.TextMuted,
                                fontFamily = AppFont,
                                fontWeight = FontWeight.Bold,
                                fontSize = 12.sp,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                    Spacer(Modifier.height(8.dp))

                    val offset = snap.calendar.firstWeekdayMon0
                    val totalSlots = offset + snap.calendar.daysInMonth
                    val rows = (totalSlots + 6) / 7

                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        for (r in 0 until rows) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                for (c in 0 until 7) {
                                    val slot = r * 7 + c
                                    val day = slot - offset + 1
                                    if (day < 1 || day > snap.calendar.daysInMonth) {
                                        Spacer(Modifier.weight(1f))
                                    } else {
                                        val isDone = snap.calendar.completedDays.contains(day)
                                        val isToday = day == snap.calendar.todayDay
                                        val isFuture = day > snap.calendar.todayDay
                                        val bg = when {
                                            isDone -> BrandColors.GreenBot.copy(alpha = 0.25f)
                                            isToday -> BrandColors.Purple
                                            else -> BrandColors.BgMid
                                        }
                                        val border = when {
                                            isDone -> BrandColors.GreenTop
                                            isToday -> BrandColors.Gold
                                            isFuture -> BrandColors.SurfaceLight.copy(alpha = 0.4f)
                                            else -> BrandColors.SurfaceLight
                                        }

                                        Box(
                                            modifier = Modifier
                                                .weight(1f)
                                                .aspectRatio(1f)
                                                .clip(RoundedCornerShape(10.dp))
                                                .background(bg)
                                                .border(if (isToday) 1.8.dp else 1.2.dp, border, RoundedCornerShape(10.dp))
                                                .clickable(enabled = !isFuture) { onPlayDay(day) },
                                            contentAlignment = Alignment.Center,
                                        ) {
                                            if (isDone) {
                                                Icon(Icons.Rounded.Check, null, tint = BrandColors.GreenTop, modifier = Modifier.size(18.dp))
                                            } else {
                                                Text(
                                                    text = day.toString(),
                                                    color = if (isFuture) BrandColors.TextMuted.copy(alpha = 0.45f) else Color.White,
                                                    fontFamily = AppFont,
                                                    fontWeight = FontWeight.ExtraBold,
                                                    fontSize = 13.sp,
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            PurplePillButton(
                label = if (snap.dailyDoneToday) "REPLAY TODAY'S CHALLENGE" else "PLAY TODAY'S CHALLENGE",
                height = 50.dp,
                onClick = { onPlayDay(snap.calendar.todayDay) },
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(12.dp))
        }
    }
}
