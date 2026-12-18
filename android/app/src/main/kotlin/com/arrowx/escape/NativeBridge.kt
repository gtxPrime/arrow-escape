package com.arrowx.escape

import org.json.JSONObject

data class CompleteInfo(
    val levelNumber: Long,
    val levelType: String,
    val stars: Int,
    val reward: Int,
    val maxStreak: Int,
    val movesUsed: Int,
    val isDaily: Boolean,
    val isSandbox: Boolean,
)

data class SessionSnapshot(
    val levelNumber: Long,
    val levelType: String,
    val isDaily: Boolean,
    val isSandbox: Boolean,
    val gridSize: Int,
    val totalArrows: Int,
    val remainingArrows: Int,
    val clearFraction: Float,
    val streak: Int,
    val wrongFlash: Boolean,
    val gameplayLives: Int,
    val maxGameplayLives: Int,
    val movesUsed: Int,
    val maxTapStreak: Int,
    val timeRemainingSec: Int,
    val totalTimeSec: Int,
    val zoom: Float,
    val previewActive: Boolean,
    val previewBlocked: Boolean,
    val deadlocked: Boolean,
    val gameOver: Boolean,
    val gameOverTimeout: Boolean,
    val complete: CompleteInfo?,
)

data class CalendarMeta(
    val monthLabel: String = "",
    val year: Int = 2026,
    val month: Int = 1,
    val todayDay: Int = 1,
    val daysInMonth: Int = 30,
    val firstWeekdayMon0: Int = 0,
    val todayKey: String = "",
    val completedDays: Set<Int> = emptySet(),
)

data class EngineSnapshot(
    val currentLevel: Long = 1L,
    val highestUnlockedLevel: Long = 1L,
    val coins: Int = 30,
    val hints: Int = 2,
    val lives: Int = 5,
    val maxLives: Int = 5,
    val heartRegenSecs: Long = 0,
    val totalScore: Int = 0,
    val equippedSkin: String = "classic",
    val arrowSpeedIndex: Int = 1,
    val soundEnabled: Boolean = true,
    val musicEnabled: Boolean = true,
    val vibrationEnabled: Boolean = true,
    val timeLimitEnabled: Boolean = true,
    val showFps: Boolean = false,
    val demoMode: Boolean = false,
    val devUnlocked: Boolean = false,
    val hasUnclaimedDailyCoin: Boolean = true,
    val streakDays: Int = 1,
    val streakCycleDay: Int = 1,
    val streakRewardCoins: Int = 15,
    val streakRewardHints: Int = 0,
    val streakRewardHearts: Int = 0,
    val hasUnclaimedStreakReward: Boolean = true,
    val dailyChallengeStreak: Int = 0,
    val dailyDoneToday: Boolean = false,
    val calendar: CalendarMeta = CalendarMeta(),
    val levelStars: List<Int> = List(500) { 0 },
    val fps: Int = 60,
    val frameMs: Float = 16.6f,
    val worstFrameMs: Float = 16.6f,
    val toastId: Long = 0L,
    val toastMsg: String? = null,
    val needHeartDialogSeq: Long = 0L,
    val session: SessionSnapshot? = null,
) {
    companion object {
        fun fromJson(json: String): EngineSnapshot {
            if (json.isBlank() || json == "{}") return EngineSnapshot()
            val o = JSONObject(json)

            val calObj = o.optJSONObject("calendar")
            val calendar = if (calObj != null) {
                val arr = calObj.optJSONArray("completed_days")
                val set = HashSet<Int>()
                if (arr != null) {
                    for (i in 0 until arr.length()) set.add(arr.optInt(i))
                }
                CalendarMeta(
                    monthLabel = calObj.optString("month_label", ""),
                    year = calObj.optInt("year", 2026),
                    month = calObj.optInt("month", 1),
                    todayDay = calObj.optInt("today_day", 1),
                    daysInMonth = calObj.optInt("days_in_month", 30),
                    firstWeekdayMon0 = calObj.optInt("first_weekday_mon0", 0),
                    todayKey = calObj.optString("today_key", ""),
                    completedDays = set,
                )
            } else {
                CalendarMeta()
            }

            val starsArr = o.optJSONArray("level_stars")
            val starsList = ArrayList<Int>(500)
            if (starsArr != null) {
                for (i in 0 until starsArr.length()) {
                    starsList.add(starsArr.optInt(i, 0))
                }
            }
            while (starsList.size < 500) starsList.add(0)

            val sObj = o.optJSONObject("session")
            val session = if (sObj != null && sObj != JSONObject.NULL) {
                val cObj = sObj.optJSONObject("complete")
                val complete = if (cObj != null && cObj != JSONObject.NULL) {
                    CompleteInfo(
                        levelNumber = cObj.optLong("level_number", 1L),
                        levelType = cObj.optString("level_type", "normal"),
                        stars = cObj.optInt("stars", 3),
                        reward = cObj.optInt("reward", 0),
                        maxStreak = cObj.optInt("max_streak", 0),
                        movesUsed = cObj.optInt("moves_used", 0),
                        isDaily = cObj.optBoolean("is_daily", false),
                        isSandbox = cObj.optBoolean("is_sandbox", false),
                    )
                } else null

                SessionSnapshot(
                    levelNumber = sObj.optLong("level_number", 1L),
                    levelType = sObj.optString("level_type", "normal"),
                    isDaily = sObj.optBoolean("is_daily", false),
                    isSandbox = sObj.optBoolean("is_sandbox", false),
                    gridSize = sObj.optInt("grid_size", 10),
                    totalArrows = sObj.optInt("total_arrows", 0),
                    remainingArrows = sObj.optInt("remaining_arrows", 0),
                    clearFraction = sObj.optDouble("clear_fraction", 0.0).toFloat(),
                    streak = sObj.optInt("streak", 0),
                    wrongFlash = sObj.optBoolean("wrong_flash", false),
                    gameplayLives = sObj.optInt("gameplay_lives", 3),
                    maxGameplayLives = sObj.optInt("max_gameplay_lives", 3),
                    movesUsed = sObj.optInt("moves_used", 0),
                    maxTapStreak = sObj.optInt("max_tap_streak", 0),
                    timeRemainingSec = sObj.optInt("time_remaining_sec", 0),
                    totalTimeSec = sObj.optInt("total_time_sec", 0),
                    zoom = sObj.optDouble("zoom", 1.0).toFloat(),
                    previewActive = sObj.optBoolean("preview_active", false),
                    previewBlocked = sObj.optBoolean("preview_blocked", false),
                    deadlocked = sObj.optBoolean("deadlocked", false),
                    gameOver = sObj.optBoolean("game_over", false),
                    gameOverTimeout = sObj.optBoolean("game_over_timeout", false),
                    complete = complete,
                )
            } else null

            return EngineSnapshot(
                currentLevel = o.optLong("current_level", 1L),
                highestUnlockedLevel = o.optLong("highest_unlocked_level", 1L),
                coins = o.optInt("coins", 30),
                hints = o.optInt("hints", 2),
                lives = o.optInt("lives", 5),
                maxLives = o.optInt("max_lives", 5),
                heartRegenSecs = o.optLong("heart_regen_secs", 0L),
                totalScore = o.optInt("total_score", 0),
                equippedSkin = o.optString("equipped_skin", "classic"),
                arrowSpeedIndex = o.optInt("arrow_speed_index", 1),
                soundEnabled = o.optBoolean("sound_enabled", true),
                musicEnabled = o.optBoolean("music_enabled", true),
                vibrationEnabled = o.optBoolean("vibration_enabled", true),
                timeLimitEnabled = o.optBoolean("time_limit_enabled", true),
                showFps = o.optBoolean("show_fps", false),
                demoMode = o.optBoolean("demo_mode", false),
                devUnlocked = o.optBoolean("dev_unlocked", false),
                hasUnclaimedDailyCoin = o.optBoolean("has_unclaimed_daily_coin", true),
                streakDays = o.optInt("streak_days", 1),
                streakCycleDay = o.optInt("streak_cycle_day", 1),
                streakRewardCoins = o.optInt("streak_reward_coins", 15),
                streakRewardHints = o.optInt("streak_reward_hints", 0),
                streakRewardHearts = o.optInt("streak_reward_hearts", 0),
                hasUnclaimedStreakReward = o.optBoolean("has_unclaimed_streak_reward", true),
                dailyChallengeStreak = o.optInt("daily_challenge_streak", 0),
                dailyDoneToday = o.optBoolean("daily_done_today", false),
                calendar = calendar,
                levelStars = starsList,
                fps = o.optInt("fps", 60),
                frameMs = o.optDouble("frame_ms", 16.6).toFloat(),
                worstFrameMs = o.optDouble("worst_frame_ms", 16.6).toFloat(),
                toastId = o.optLong("toast_id", 0L),
                toastMsg = if (o.isNull("toast_msg")) null else o.optString("toast_msg"),
                needHeartDialogSeq = o.optLong("need_heart_dialog_seq", 0L),
                session = session,
            )
        }
    }
}

object NativeBridge {
    init {
        System.loadLibrary("arrow_escape")
    }

    external fun nativeInit(activity: MainActivity, dataDir: String, density: Float)
    external fun nativeSurfaceCreated()
    external fun nativeSurfaceChanged(widthPx: Int, heightPx: Int)
    external fun nativeDrawFrame(): Boolean
    external fun nativeTouch(action: Int, pointerId: Long, xPx: Float, yPx: Float): Boolean
    external fun nativeSetBoardState(visible: Boolean, paused: Boolean, topInsetPx: Float, bottomInsetPx: Float)
    external fun nativeGetSnapshotJson(): String

    external fun nativeStartLevel(levelNum: Long): Boolean
    external fun nativeStartDaily(day: Int): Boolean
    external fun nativeStartSandbox(levelNum: Long, gridSize: Int): Boolean
    external fun nativeRestartLevel()
    external fun nativeExitLevel()
    external fun nativeUseHint(): Boolean
    external fun nativeResetCamera()
    external fun nativeReviveWithCoins(): Boolean
    external fun nativeDismissDeadlockInspect()

    external fun nativeEquipSkin(skinId: String)
    external fun nativeShopPurchase(itemCode: Int): Boolean
    external fun nativeClaimStreakReward(): Boolean
    external fun nativeSetSetting(key: String, value: Int)
    external fun nativeResetProgress()
    external fun nativeUnlockDevMode(pin: String): Boolean
    external fun nativeDevAction(action: Int, arg: Long)
}
