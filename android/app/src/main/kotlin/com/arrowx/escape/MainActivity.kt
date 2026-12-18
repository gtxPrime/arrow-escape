package com.arrowx.escape

import android.annotation.SuppressLint
import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.SoundPool
import android.opengl.GLSurfaceView
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.view.MotionEvent
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import androidx.core.view.WindowCompat
import com.arrowx.escape.ui.AppScreen
import com.arrowx.escape.ui.ConfettiOverlay
import com.arrowx.escape.ui.ConfirmRibbonDialog
import com.arrowx.escape.ui.DailyChallengeScreen
import com.arrowx.escape.ui.DeadlockDialog
import com.arrowx.escape.ui.DevMenuDialog
import com.arrowx.escape.ui.FpsBadgeOverlay
import com.arrowx.escape.ui.GameOverDialog
import com.arrowx.escape.ui.HeartRequiredDialog
import com.arrowx.escape.ui.HowToPlayDialog
import com.arrowx.escape.ui.LevelCompleteDialog
import com.arrowx.escape.ui.LevelSelectScreen
import com.arrowx.escape.ui.MainMenuScreen
import com.arrowx.escape.ui.MenuBackgroundCanvas
import com.arrowx.escape.ui.PauseDialog
import com.arrowx.escape.ui.PlayingHudOverlay
import com.arrowx.escape.ui.SettingsDialog
import com.arrowx.escape.ui.ShopDialog
import com.arrowx.escape.ui.ToastOverlay
import kotlinx.coroutines.delay
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

class MainActivity : ComponentActivity() {
    private lateinit var glView: GLSurfaceView
    private var soundPool: SoundPool? = null
    private var clickSoundId = 0
    private var exitSoundId = 0
    private var wrongSoundId = 0
    private var winSoundId = 0
    private var loseSoundId = 0
    private var bgMusic: MediaPlayer? = null
    private var musicDesired = false
    private var vibrator: Vibrator? = null

    private var snapState by mutableStateOf(EngineSnapshot())
    @Volatile
    private var refreshQueued = false

    private var backHandler: (() -> Boolean)? = null

    @SuppressLint("ClickableViewAccessibility")
    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)

        val density = resources.displayMetrics.density
        NativeBridge.nativeInit(this, filesDir.absolutePath, density)
        snapState = EngineSnapshot.fromJson(NativeBridge.nativeGetSnapshotJson())

        initAudioAndHaptics()

        glView = GLSurfaceView(this).apply {
            setEGLContextClientVersion(3)
            preserveEGLContextOnPause = true
            setRenderer(object : GLSurfaceView.Renderer {
                override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
                    NativeBridge.nativeSurfaceCreated()
                }

                override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
                    NativeBridge.nativeSurfaceChanged(width, height)
                }

                override fun onDrawFrame(gl: GL10?) {
                    if (NativeBridge.nativeDrawFrame()) {
                        scheduleSnapshotRefresh()
                    }
                }
            })
            renderMode = GLSurfaceView.RENDERMODE_CONTINUOUSLY

            setOnTouchListener { _, event ->
                var dirty = false
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> {
                        val idx = event.actionIndex
                        dirty = NativeBridge.nativeTouch(0, event.getPointerId(idx).toLong(), event.getX(idx), event.getY(idx))
                    }
                    MotionEvent.ACTION_MOVE -> {
                        for (i in 0 until event.pointerCount) {
                            if (NativeBridge.nativeTouch(1, event.getPointerId(i).toLong(), event.getX(i), event.getY(i))) {
                                dirty = true
                            }
                        }
                    }
                    MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP -> {
                        val idx = event.actionIndex
                        dirty = NativeBridge.nativeTouch(2, event.getPointerId(idx).toLong(), event.getX(idx), event.getY(idx))
                    }
                    MotionEvent.ACTION_CANCEL -> {
                        for (i in 0 until event.pointerCount) {
                            if (NativeBridge.nativeTouch(3, event.getPointerId(i).toLong(), event.getX(i), event.getY(i))) {
                                dirty = true
                            }
                        }
                    }
                }
                if (dirty) scheduleSnapshotRefresh()
                true
            }
        }

        val composeView = ComposeView(this).apply {
            setContent {
                ArrowEscapeComposeRoot()
            }
        }

        val root = FrameLayout(this).apply {
            addView(glView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            addView(composeView, FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT)
        }
        setContentView(root)

        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                val handled = backHandler?.invoke() ?: false
                if (!handled) {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                    isEnabled = true
                }
            }
        })
    }

    private fun scheduleSnapshotRefresh() {
        if (!refreshQueued) {
            refreshQueued = true
            runOnUiThread {
                refreshQueued = false
                snapState = EngineSnapshot.fromJson(NativeBridge.nativeGetSnapshotJson())
            }
        }
    }

    private fun refreshNow() {
        snapState = EngineSnapshot.fromJson(NativeBridge.nativeGetSnapshotJson())
    }

    @Composable
    private fun ArrowEscapeComposeRoot() {
        val snap = snapState
        var screen by remember { mutableStateOf(AppScreen.MainMenu) }
        var showPause by remember { mutableStateOf(false) }
        var showSettings by remember { mutableStateOf(false) }
        var showShop by remember { mutableStateOf(false) }
        var shopTab by remember { mutableIntStateOf(0) }
        var showHowToPlay by remember { mutableStateOf(false) }
        var showDevMenu by remember { mutableStateOf(false) }
        var showRestartConfirm by remember { mutableStateOf(false) }
        var showExitConfirm by remember { mutableStateOf(false) }
        var showResetConfirm by remember { mutableStateOf(false) }
        var showHeartDialog by remember { mutableStateOf(false) }

        var lastHeartSeq by remember { mutableLongStateOf(0L) }
        LaunchedEffect(snap.needHeartDialogSeq) {
            if (snap.needHeartDialogSeq > lastHeartSeq) {
                lastHeartSeq = snap.needHeartDialogSeq
                showHeartDialog = true
            }
        }

        var visibleToast by remember { mutableStateOf<String?>(null) }
        LaunchedEffect(snap.toastId) {
            if (snap.toastId > 0L && snap.toastMsg != null) {
                visibleToast = snap.toastMsg
                delay(2000L)
                visibleToast = null
            }
        }

        var topInsetPx by remember { mutableFloatStateOf(220f) }
        var bottomInsetPx by remember { mutableFloatStateOf(72f) }

        val clickIfSound = {
            if (snap.soundEnabled) nativePlayClick()
        }

        val anyModalOpen = showPause || showSettings || showShop || showHowToPlay || showDevMenu ||
            showRestartConfirm || showExitConfirm || showResetConfirm || showHeartDialog

        SideEffect {
            NativeBridge.nativeSetBoardState(
                screen == AppScreen.Playing,
                anyModalOpen,
                topInsetPx,
                bottomInsetPx,
            )
            backHandler = {
                when {
                    showResetConfirm -> { showResetConfirm = false; true }
                    showHowToPlay -> { showHowToPlay = false; true }
                    showShop -> { showShop = false; true }
                    showSettings -> { showSettings = false; true }
                    showPause -> { showPause = false; true }
                    showDevMenu -> { showDevMenu = false; true }
                    showRestartConfirm -> { showRestartConfirm = false; true }
                    showExitConfirm -> { showExitConfirm = false; true }
                    showHeartDialog -> { showHeartDialog = false; true }
                    screen == AppScreen.Playing -> {
                        val s = snap.session
                        if (s == null || (s.complete == null && !s.gameOver && !s.deadlocked)) {
                            showExitConfirm = true
                        }
                        true
                    }
                    screen == AppScreen.LevelSelect || screen == AppScreen.DailyChallenge -> {
                        screen = AppScreen.MainMenu
                        true
                    }
                    else -> false
                }
            }
        }

        Box(modifier = Modifier.fillMaxSize()) {
            when (screen) {
                AppScreen.MainMenu -> {
                    MenuBackgroundCanvas()
                    MainMenuScreen(
                        snap = snap,
                        onPlayNow = {
                            clickIfSound()
                            if (NativeBridge.nativeStartLevel(snap.currentLevel)) {
                                screen = AppScreen.Playing
                            }
                            refreshNow()
                        },
                        onOpenLevels = {
                            clickIfSound()
                            screen = AppScreen.LevelSelect
                        },
                        onOpenDaily = {
                            clickIfSound()
                            screen = AppScreen.DailyChallenge
                        },
                        onOpenShop = { tab ->
                            clickIfSound()
                            shopTab = tab
                            showShop = true
                        },
                        onOpenSettings = {
                            clickIfSound()
                            showSettings = true
                        },
                        onOpenHowToPlay = {
                            clickIfSound()
                            showHowToPlay = true
                        },
                        onOpenHeartDialog = {
                            clickIfSound()
                            showHeartDialog = true
                        },
                        onToggleAudio = {
                            NativeBridge.nativeSetSetting("toggle_audio", 0)
                            refreshNow()
                        },
                        onOpenDevMenu = {
                            clickIfSound()
                            showDevMenu = true
                        },
                    )
                }

                AppScreen.LevelSelect -> {
                    LevelSelectScreen(
                        snap = snap,
                        onBack = {
                            clickIfSound()
                            screen = AppScreen.MainMenu
                        },
                        onSelectLevel = { lvl ->
                            clickIfSound()
                            if (NativeBridge.nativeStartLevel(lvl)) {
                                screen = AppScreen.Playing
                            }
                            refreshNow()
                        },
                        onOpenHeartDialog = {
                            clickIfSound()
                            showHeartDialog = true
                        },
                    )
                }

                AppScreen.DailyChallenge -> {
                    DailyChallengeScreen(
                        snap = snap,
                        onBack = {
                            clickIfSound()
                            screen = AppScreen.MainMenu
                        },
                        onPlayDay = { day ->
                            clickIfSound()
                            if (NativeBridge.nativeStartDaily(day)) {
                                screen = AppScreen.Playing
                            }
                            refreshNow()
                        },
                        onClaimStreakReward = {
                            clickIfSound()
                            NativeBridge.nativeClaimStreakReward()
                            refreshNow()
                        },
                    )
                }

                AppScreen.Playing -> {
                    val sess = snap.session
                    if (sess != null) {
                        PlayingHudOverlay(
                            snap = snap,
                            sess = sess,
                            onPause = {
                                clickIfSound()
                                showPause = true
                            },
                            onUseHint = {
                                NativeBridge.nativeUseHint()
                                refreshNow()
                            },
                            onOpenSettings = {
                                clickIfSound()
                                showSettings = true
                            },
                            onResetCamera = {
                                clickIfSound()
                                NativeBridge.nativeResetCamera()
                                refreshNow()
                            },
                            onInsetsChanged = { t, b ->
                                topInsetPx = t
                                bottomInsetPx = b
                                NativeBridge.nativeSetBoardState(true, anyModalOpen, t, b)
                            },
                        )

                        val comp = sess.complete
                        if (comp != null) {
                            var showCompleteModal by remember(comp.levelNumber, comp.movesUsed) { mutableStateOf(false) }
                            LaunchedEffect(comp) {
                                showCompleteModal = false
                                delay(950L)
                                showCompleteModal = true
                            }
                            if (showCompleteModal) {
                                LevelCompleteDialog(
                                    info = comp,
                                    onNextLevel = {
                                        clickIfSound()
                                        val next = comp.levelNumber + 1L
                                        NativeBridge.nativeStartLevel(next)
                                        refreshNow()
                                    },
                                    onReplay = {
                                        clickIfSound()
                                        NativeBridge.nativeRestartLevel()
                                        refreshNow()
                                    },
                                    onMenu = {
                                        clickIfSound()
                                        NativeBridge.nativeExitLevel()
                                        screen = AppScreen.MainMenu
                                        refreshNow()
                                    },
                                )
                            }
                            ConfettiOverlay()
                        } else if (sess.gameOver) {
                            GameOverDialog(
                                timeout = sess.gameOverTimeout,
                                coins = snap.coins,
                                onRevive = {
                                    clickIfSound()
                                    NativeBridge.nativeReviveWithCoins()
                                    refreshNow()
                                },
                                onRetry = {
                                    clickIfSound()
                                    NativeBridge.nativeRestartLevel()
                                    refreshNow()
                                },
                                onMenu = {
                                    clickIfSound()
                                    NativeBridge.nativeExitLevel()
                                    screen = AppScreen.MainMenu
                                    refreshNow()
                                },
                            )
                        } else if (sess.deadlocked) {
                            DeadlockDialog(
                                onUseHint = {
                                    NativeBridge.nativeUseHint()
                                    refreshNow()
                                },
                                onInspect = {
                                    clickIfSound()
                                    NativeBridge.nativeDismissDeadlockInspect()
                                    refreshNow()
                                },
                                onRestart = {
                                    clickIfSound()
                                    NativeBridge.nativeRestartLevel()
                                    refreshNow()
                                },
                            )
                        }
                    }
                }
            }

            // Global Modals
            if (showPause && screen == AppScreen.Playing) {
                PauseDialog(
                    onResume = {
                        clickIfSound()
                        showPause = false
                    },
                    onRestart = {
                        clickIfSound()
                        showPause = false
                        NativeBridge.nativeRestartLevel()
                        refreshNow()
                    },
                    onMenu = {
                        clickIfSound()
                        showPause = false
                        NativeBridge.nativeExitLevel()
                        screen = AppScreen.MainMenu
                        refreshNow()
                    },
                )
            }

            if (showSettings) {
                SettingsDialog(
                    snap = snap,
                    inGame = screen == AppScreen.Playing,
                    onSetSetting = { key, v ->
                        clickIfSound()
                        NativeBridge.nativeSetSetting(key, v)
                        refreshNow()
                    },
                    onOpenHowToPlay = {
                        clickIfSound()
                        showSettings = false
                        showHowToPlay = true
                    },
                    onRestartLevel = {
                        clickIfSound()
                        showSettings = false
                        showRestartConfirm = true
                    },
                    onExitLevel = {
                        clickIfSound()
                        showSettings = false
                        showExitConfirm = true
                    },
                    onRequestReset = {
                        clickIfSound()
                        showSettings = false
                        showResetConfirm = true
                    },
                    onClose = {
                        clickIfSound()
                        showSettings = false
                    },
                )
            }

            if (showShop) {
                ShopDialog(
                    snap = snap,
                    initialTab = shopTab,
                    onEquipSkin = { id ->
                        clickIfSound()
                        NativeBridge.nativeEquipSkin(id)
                        refreshNow()
                    },
                    onPurchaseItem = { code ->
                        clickIfSound()
                        NativeBridge.nativeShopPurchase(code)
                        refreshNow()
                    },
                    onClose = {
                        clickIfSound()
                        showShop = false
                    },
                )
            }

            if (showHowToPlay) {
                HowToPlayDialog(
                    onClose = {
                        clickIfSound()
                        showHowToPlay = false
                    },
                )
            }

            if (showHeartDialog) {
                HeartRequiredDialog(
                    snap = snap,
                    onBuyHeart = {
                        clickIfSound()
                        if (NativeBridge.nativeShopPurchase(3)) {
                            showHeartDialog = false
                        }
                        refreshNow()
                    },
                    onClose = {
                        clickIfSound()
                        showHeartDialog = false
                    },
                )
            }

            if (showRestartConfirm) {
                ConfirmRibbonDialog(
                    title = "RESTART LEVEL?",
                    message = "Restarting will reset this puzzle from the beginning.",
                    confirmLabel = "RESTART",
                    destructive = false,
                    onConfirm = {
                        clickIfSound()
                        showRestartConfirm = false
                        NativeBridge.nativeRestartLevel()
                        refreshNow()
                    },
                    onCancel = {
                        clickIfSound()
                        showRestartConfirm = false
                    },
                )
            }

            if (showExitConfirm) {
                ConfirmRibbonDialog(
                    title = "EXIT LEVEL?",
                    message = "Leave this puzzle and return to the main menu?",
                    confirmLabel = "EXIT",
                    destructive = true,
                    onConfirm = {
                        clickIfSound()
                        showExitConfirm = false
                        NativeBridge.nativeExitLevel()
                        screen = AppScreen.MainMenu
                        refreshNow()
                    },
                    onCancel = {
                        clickIfSound()
                        showExitConfirm = false
                    },
                )
            }

            if (showResetConfirm) {
                ConfirmRibbonDialog(
                    title = "RESET PROGRESS?",
                    message = "This will reset your levels and score back to Level 1. Are you sure?",
                    confirmLabel = "RESET",
                    destructive = true,
                    onConfirm = {
                        clickIfSound()
                        showResetConfirm = false
                        NativeBridge.nativeResetProgress()
                        refreshNow()
                    },
                    onCancel = {
                        clickIfSound()
                        showResetConfirm = false
                    },
                )
            }

            if (showDevMenu) {
                DevMenuDialog(
                    snap = snap,
                    onUnlockPin = { pin ->
                        clickIfSound()
                        NativeBridge.nativeUnlockDevMode(pin)
                        refreshNow()
                    },
                    onToggleDemo = { on ->
                        NativeBridge.nativeSetSetting("demo_mode", if (on) 1 else 0)
                        refreshNow()
                    },
                    onDevAction = { act, arg ->
                        clickIfSound()
                        NativeBridge.nativeDevAction(act, arg)
                        refreshNow()
                    },
                    onPlayLevel = { lvl ->
                        clickIfSound()
                        showDevMenu = false
                        if (NativeBridge.nativeStartLevel(lvl)) {
                            screen = AppScreen.Playing
                        }
                        refreshNow()
                    },
                    onLaunchSandbox = { lvl, gs ->
                        clickIfSound()
                        showDevMenu = false
                        if (NativeBridge.nativeStartSandbox(lvl, gs)) {
                            screen = AppScreen.Playing
                        }
                        refreshNow()
                    },
                    onClose = {
                        clickIfSound()
                        showDevMenu = false
                    },
                )
            }

            val sessModalOpen = (screen == AppScreen.Playing) && snap.session?.let {
                it.complete != null || it.gameOver || it.deadlocked
            } == true
            if (!anyModalOpen && !sessModalOpen) {
                FpsBadgeOverlay(snap, inGame = screen == AppScreen.Playing)
            }
            ToastOverlay(visibleToast)
        }
    }

    private fun initAudioAndHaptics() {
        vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
            vm?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_GAME)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        soundPool = SoundPool.Builder()
            .setMaxStreams(6)
            .setAudioAttributes(attrs)
            .build().apply {
                try {
                    clickSoundId = load(assets.openFd("audio/click.ogg"), 1)
                    exitSoundId = load(assets.openFd("audio/swoosh_18.mp3"), 1)
                    wrongSoundId = load(assets.openFd("audio/wrong.wav"), 1)
                    winSoundId = load(assets.openFd("audio/win.wav"), 1)
                    loseSoundId = load(assets.openFd("audio/lose.wav"), 1)
                } catch (_: Exception) {}
            }
    }

    @Suppress("unused")
    fun nativePlayClick() {
        if (clickSoundId != 0) {
            soundPool?.play(clickSoundId, 0.8f, 0.8f, 1, 0, 1.0f)
        }
    }

    @Suppress("unused")
    fun nativePlayExit() {
        if (exitSoundId != 0) {
            soundPool?.play(exitSoundId, 0.85f, 0.85f, 1, 0, 1.0f)
        }
    }

    @Suppress("unused")
    fun nativePlayWrong() {
        if (wrongSoundId != 0) {
            soundPool?.play(wrongSoundId, 0.9f, 0.9f, 1, 0, 1.0f)
        }
    }

    @Suppress("unused")
    fun nativePlayWin() {
        if (winSoundId != 0) {
            soundPool?.play(winSoundId, 0.95f, 0.95f, 1, 0, 1.0f)
        }
    }

    @Suppress("unused")
    fun nativePlayLose() {
        if (loseSoundId != 0) {
            soundPool?.play(loseSoundId, 0.9f, 0.9f, 1, 0, 1.0f)
        }
    }

    @Suppress("unused")
    fun nativeSetMusic(enabled: Boolean) {
        musicDesired = enabled
        runOnUiThread {
            if (enabled) {
                if (bgMusic == null) {
                    try {
                        val afd = assets.openFd("audio/underwater.mp3")
                        bgMusic = MediaPlayer().apply {
                            setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                            afd.close()
                            isLooping = true
                            setVolume(0.35f, 0.35f)
                            prepare()
                            start()
                        }
                    } catch (_: Exception) {}
                } else if (bgMusic?.isPlaying == false) {
                    bgMusic?.start()
                }
            } else {
                bgMusic?.pause()
            }
        }
    }

    @Suppress("unused")
    fun nativeVibrateLight() {
        val v = vibrator ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            v.vibrate(VibrationEffect.createOneShot(18, 80))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(18)
        }
    }

    @Suppress("unused")
    fun nativeVibrateMedium() {
        val v = vibrator ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            v.vibrate(VibrationEffect.createOneShot(40, 180))
        } else {
            @Suppress("DEPRECATION")
            v.vibrate(40)
        }
    }

    override fun onPause() {
        super.onPause()
        glView.onPause()
        bgMusic?.pause()
    }

    override fun onResume() {
        super.onResume()
        glView.onResume()
        if (musicDesired) {
            bgMusic?.start()
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        soundPool?.release()
        bgMusic?.release()
    }
}
