package com.arrowx.escape.ui

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import com.arrowx.escape.R

object BrandColors {
    val BgTop = Color(0xFF1A0A3C)
    val BgMid = Color(0xFF1E1045)
    val BgBottom = Color(0xFF120830)
    val MenuBgTop = Color(0xFF261247)
    val MenuBgMid = Color(0xFF1E0E3B)
    val MenuBgBot = Color(0xFF14082B)

    val Surface = Color(0xFF2A1A5E)
    val SurfaceLight = Color(0xFF3D2880)
    val Purple = Color(0xFF7B2FBE)
    val PurpleBright = Color(0xFF9E54FF)
    val PurpleDark = Color(0xFF4A1A8C)
    val PurpleRibTop = Color(0xFF8B3EE8)
    val PurpleRibBot = Color(0xFF5B1AA8)
    val PurpleRibTail = Color(0xFF6B24BF)

    val Gold = Color(0xFFF5A623)
    val GoldLight = Color(0xFFFFD15C)
    val GoldDark = Color(0xFFC99824)
    val GoldBtnTop = Color(0xFFFFC738)
    val GoldBtnBot = Color(0xFFF09B16)
    val GoldBtnShadow = Color(0xFFB56A00)
    val GoldTextDark = Color(0xFF382006)

    val GreenTop = Color(0xFF2ED573)
    val GreenBot = Color(0xFF1E9C52)
    val GreenShadow = Color(0xFF15733C)
    val GreenBorder = Color(0xFF68EE9F)
    val GreenBadgeBg = Color(0xFF136636)

    val Red = Color(0xFFE74C3C)
    val HeartRed = Color(0xFFFF4D79)
    val HeartBorder = Color(0xFFD83264)
    val TealPlus = Color(0xFF00BFA5)

    val CreamBg = Color(0xFFFFF9EE)
    val CreamInner = Color(0xFFFFFDF8)
    val CreamBorder = Color(0xFFEBE0CC)
    val TextDark = Color(0xFF2C194D)
    val TextSubDark = Color(0xFF6B5885)
    val TextMuted = Color(0xFF9E8FBF)
}

val AppFont = FontFamily(
    Font(R.font.poppins_bold, FontWeight.Bold),
    Font(R.font.poppins_extrabold, FontWeight.ExtraBold),
    Font(R.font.poppins_extrabold, FontWeight.Black),
)

enum class AppScreen {
    MainMenu,
    LevelSelect,
    DailyChallenge,
    Playing,
}

enum class LevelCategory { Tutorial, Normal, Boss, God }

fun levelCategoryFor(level: Long): LevelCategory {
    if (level <= 3L) return LevelCategory.Tutorial
    val pos = ((level - 4L) % 7L) + 1L
    return when (pos) {
        7L -> LevelCategory.God
        4L -> LevelCategory.Boss
        else -> LevelCategory.Normal
    }
}

fun formatNumber(n: Int): String = "%,d".format(n)

fun formatCountdown(totalSecs: Long): String {
    val s = totalSecs.coerceAtLeast(0L)
    val m = s / 60
    val rem = s % 60
    return "%02d:%02d".format(m, rem)
}
