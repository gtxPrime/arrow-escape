package com.arrowx.escape.ui

import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.PI
import kotlin.math.sin

@Composable
fun MenuBackgroundCanvas(modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.fillMaxSize()) {
        drawRect(
            brush = Brush.verticalGradient(
                listOf(BrandColors.MenuBgTop, BrandColors.MenuBgMid, BrandColors.MenuBgBot)
            )
        )

        val spacing = 48.dp.toPx()
        val dotCol = Color(0x405A3E8A)
        val crossCol = Color(0x4C6B4CA3)
        val crossHalf = 4.dp.toPx()

        var row = 0
        var y = spacing
        while (y < size.height) {
            var col = 0
            var x = spacing * 0.5f
            while (x < size.width) {
                if ((row + col) % 2 == 0) {
                    drawLine(crossCol, Offset(x - crossHalf, y), Offset(x + crossHalf, y), 1.2.dp.toPx())
                    drawLine(crossCol, Offset(x, y - crossHalf), Offset(x, y + crossHalf), 1.2.dp.toPx())
                } else {
                    drawCircle(dotCol, 1.4.dp.toPx(), Offset(x, y))
                }
                x += spacing
                col++
            }
            y += spacing
            row++
        }

        // Floating Stylized Background Arrows (matching _BackgroundArrowsPattern)
        val h = size.height
        val w = size.width
        drawStylizedArrow(Offset(32.dp.toPx(), h * 0.22f), 90f, 24.dp.toPx(), 48.dp.toPx(), Color(0xFF2196F3))
        drawStylizedArrow(Offset(w - 46.dp.toPx(), h * 0.19f), 180f, 24.dp.toPx(), 50.dp.toPx(), Color(0xFF9E7C3E))
        drawStylizedArrow(Offset(26.dp.toPx(), h * 0.53f), 0f, 22.dp.toPx(), 40.dp.toPx(), Color(0xFF389679))
        drawStylizedArrow(Offset(40.dp.toPx(), h * 0.78f), 90f, 24.dp.toPx(), 46.dp.toPx(), Color(0xFF5D4099))
        drawRoundRect(
            color = Color(0xFF8B6C35),
            topLeft = Offset(w - 58.dp.toPx(), h * 0.74f),
            size = Size(16.dp.toPx(), 42.dp.toPx()),
            cornerRadius = CornerRadius(4.dp.toPx(), 4.dp.toPx()),
        )
    }
}

private fun DrawScope.drawStylizedArrow(
    center: Offset,
    deg: Float,
    w: Float,
    h: Float,
    color: Color,
) {
    rotate(degrees = deg, pivot = center) {
        val hw = w * 0.5f
        val hh = h * 0.5f
        val neckY = center.y - hh + w * 0.68f
        val sw = w * 0.18f
        val head = Path().apply {
            moveTo(center.x, center.y - hh)
            lineTo(center.x + hw, neckY)
            lineTo(center.x - hw, neckY)
            close()
        }
        drawPath(head, color)
        drawRect(
            color = color,
            topLeft = Offset(center.x - sw, neckY - 1f),
            size = Size(sw * 2f, (center.y + hh) - neckY + 1f),
        )
    }
}

@Composable
fun PurpleCircleButton(
    icon: ImageVector,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 44.dp,
    badgeCount: Int? = null,
    pulseDot: Boolean = false,
) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.92f else 1f, tween(90), label = "circleScale")

    val inf = rememberInfiniteTransition(label = "pulse")
    val pulse by inf.animateFloat(
        initialValue = 0.85f,
        targetValue = 1.18f,
        animationSpec = infiniteRepeatable(tween(750), RepeatMode.Reverse),
        label = "pulseDot",
    )

    Box(
        modifier = modifier
            .size(size)
            .scale(scale),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .shadow(6.dp, CircleShape, ambientColor = Color(0x905615B3), spotColor = Color(0x905615B3))
                .clip(CircleShape)
                .background(
                    Brush.verticalGradient(listOf(Color(0xFF944DF0), Color(0xFF6B24C7)))
                )
                .border(1.6.dp, Color.White.copy(alpha = 0.82f), CircleShape)
                .clickable(interactionSource = src, indication = null, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = Color.White,
                modifier = Modifier.size(size * 0.52f),
            )
        }

        if (badgeCount != null) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = 3.dp, y = (-3).dp)
                    .size(19.dp)
                    .clip(CircleShape)
                    .background(Color(0xFFFF3366))
                    .border(1.5.dp, Color.White, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = badgeCount.toString(),
                    color = Color.White,
                    fontFamily = AppFont,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 10.sp,
                )
            }
        } else if (pulseDot) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .offset(x = (-1).dp, y = (-1).dp)
                    .scale(pulse)
                    .size(11.dp)
                    .clip(CircleShape)
                    .background(Color(0xFFFF496B))
                    .border(1.5.dp, Color.White, CircleShape)
            )
        }
    }
}

@Composable
fun ResourcePill(
    icon: ImageVector,
    iconTint: Color,
    value: String,
    borderColor: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.94f else 1f, tween(90), label = "pillScale")

    Row(
        modifier = modifier
            .scale(scale)
            .height(29.dp)
            .shadow(4.dp, RoundedCornerShape(15.dp))
            .clip(RoundedCornerShape(15.dp))
            .background(Color(0xFF1B0B33))
            .border(1.4.dp, borderColor, RoundedCornerShape(15.dp))
            .clickable(interactionSource = src, indication = null, onClick = onClick)
            .padding(start = 7.dp, end = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = iconTint, modifier = Modifier.size(14.dp))
        Spacer(Modifier.width(4.dp))
        Text(
            text = value,
            color = Color.White,
            fontFamily = AppFont,
            fontWeight = FontWeight.ExtraBold,
            fontSize = 11.sp,
            maxLines = 1,
        )
        Spacer(Modifier.width(5.dp))
        Box(
            modifier = Modifier
                .size(20.dp)
                .clip(CircleShape)
                .background(BrandColors.TealPlus),
            contentAlignment = Alignment.Center,
        ) {
            Icon(Icons.Rounded.Add, null, tint = Color.White, modifier = Modifier.size(13.dp))
        }
    }
}

@Composable
fun RibbonHeader(
    title: String,
    modifier: Modifier = Modifier,
    bannerWidth: Dp = 216.dp,
    height: Dp = 40.dp,
    fontSize: TextUnit = 16.sp,
    topColor: Color = BrandColors.PurpleRibTop,
    botColor: Color = BrandColors.PurpleRibBot,
    tailColor: Color = BrandColors.PurpleRibTail,
) {
    val tailW = 24.dp
    val tailDrop = 6.dp
    Box(
        modifier = modifier
            .width(bannerWidth + tailW * 2)
            .height(height + tailDrop + 4.dp),
        contentAlignment = Alignment.TopCenter,
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val tw = tailW.toPx()
            val bh = height.toPx()
            val td = tailDrop.toPx()
            val bw = size.width - tw * 2f
            val left = tw
            val right = left + bw
            val foldCol = Color(0xFF240A48)

            // Left notched tail
            val lt = Path().apply {
                moveTo(0f, td)
                lineTo(left + 6.dp.toPx(), td)
                lineTo(left + 6.dp.toPx(), td + bh)
                lineTo(0f, td + bh)
                lineTo(10.dp.toPx(), td + bh * 0.5f)
                close()
            }
            drawPath(lt, tailColor)
            drawLine(BrandColors.GoldLight, Offset(0f, td + 1.dp.toPx()), Offset(left, td + 1.dp.toPx()), 2.dp.toPx())
            drawLine(BrandColors.GoldDark, Offset(0f, td + bh - 1.dp.toPx()), Offset(left, td + bh - 1.dp.toPx()), 2.dp.toPx())
            val lFold = Path().apply {
                moveTo(left, td)
                lineTo(left + 6.dp.toPx(), td)
                lineTo(left, bh)
                close()
            }
            drawPath(lFold, foldCol)

            // Right notched tail
            val rt = Path().apply {
                moveTo(right - 6.dp.toPx(), td)
                lineTo(size.width, td)
                lineTo(size.width - 10.dp.toPx(), td + bh * 0.5f)
                lineTo(size.width, td + bh)
                lineTo(right - 6.dp.toPx(), td + bh)
                close()
            }
            drawPath(rt, tailColor)
            drawLine(BrandColors.GoldLight, Offset(right, td + 1.dp.toPx()), Offset(size.width, td + 1.dp.toPx()), 2.dp.toPx())
            drawLine(BrandColors.GoldDark, Offset(right, td + bh - 1.dp.toPx()), Offset(size.width, td + bh - 1.dp.toPx()), 2.dp.toPx())
            val rFold = Path().apply {
                moveTo(right - 6.dp.toPx(), td)
                lineTo(right, td)
                lineTo(right, bh)
                close()
            }
            drawPath(rFold, foldCol)

            // Banner drop shadow + vertical gradient + gold trim
            drawRoundRect(
                color = Color(0x70000000),
                topLeft = Offset(left, 4.dp.toPx()),
                size = Size(bw, bh),
                cornerRadius = CornerRadius(3.dp.toPx(), 3.dp.toPx()),
            )
            drawRect(
                brush = Brush.verticalGradient(listOf(topColor, botColor), startY = 0f, endY = bh),
                topLeft = Offset(left, 0f),
                size = Size(bw, bh),
            )
            drawLine(BrandColors.GoldLight, Offset(left, 1.dp.toPx()), Offset(right, 1.dp.toPx()), 2.2.dp.toPx())
            drawLine(BrandColors.GoldDark, Offset(left, bh - 1.dp.toPx()), Offset(right, bh - 1.dp.toPx()), 2.2.dp.toPx())
        }

        Box(
            modifier = Modifier
                .width(bannerWidth)
                .height(height),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = title,
                color = Color(0x96000000),
                fontFamily = AppFont,
                fontWeight = FontWeight.ExtraBold,
                fontSize = fontSize,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.offset(y = 1.5.dp),
            )
            Text(
                text = title,
                color = Color.White,
                fontFamily = AppFont,
                fontWeight = FontWeight.ExtraBold,
                fontSize = fontSize,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
fun PlayNowButton(
    currentLevel: Long,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 48.dp,
) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, tween(90), label = "playBtn")

    Box(
        modifier = modifier
            .fillMaxWidth()
            .scale(scale)
            .height(height + 5.dp)
            .clickable(interactionSource = src, indication = null, onClick = onClick),
    ) {
        // 3D beveled bottom lip
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .align(Alignment.BottomCenter)
                .clip(RoundedCornerShape(16.dp))
                .background(BrandColors.GreenShadow)
        )
        // Main face
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .align(Alignment.TopCenter)
                .offset(y = if (pressed) 2.dp else 0.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(Brush.verticalGradient(listOf(BrandColors.GreenTop, BrandColors.GreenBot)))
                .border(2.dp, BrandColors.GreenBorder, RoundedCornerShape(16.dp))
                .padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(BrandColors.GreenBadgeBg)
                    .padding(horizontal = 10.dp, vertical = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "LVL $currentLevel",
                    color = Color(0xFFD4FFE2),
                    fontFamily = AppFont,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = if (currentLevel >= 1_000_000L) 9.5.sp else 11.5.sp,
                    maxLines = 1,
                )
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = "PLAY NOW",
                    color = Color.White,
                    fontFamily = AppFont,
                    fontWeight = FontWeight.ExtraBold,
                    fontSize = 15.5.sp,
                    letterSpacing = 0.4.sp,
                )
                Spacer(Modifier.width(4.dp))
                Icon(Icons.Rounded.PlayArrow, null, tint = Color(0xFFFFD45E), modifier = Modifier.size(17.dp))
            }

            Box(
                modifier = Modifier
                    .size(29.dp)
                    .clip(CircleShape)
                    .background(BrandColors.GreenBadgeBg),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Rounded.PlayArrow, null, tint = Color.White, modifier = Modifier.size(18.dp))
            }
        }
    }
}

@Composable
fun ActionGameButton(
    label: String,
    leftIcon: ImageVector,
    rightIcon: ImageVector,
    topColor: Color,
    botColor: Color,
    shadowColor: Color,
    textColor: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 42.dp,
) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, tween(90), label = "actBtn")

    Box(
        modifier = modifier
            .fillMaxWidth()
            .scale(scale)
            .height(height + 4.dp)
            .clickable(interactionSource = src, indication = null, onClick = onClick),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .align(Alignment.BottomCenter)
                .clip(RoundedCornerShape(15.dp))
                .background(shadowColor)
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .align(Alignment.TopCenter)
                .offset(y = if (pressed) 2.dp else 0.dp)
                .clip(RoundedCornerShape(15.dp))
                .background(Brush.verticalGradient(listOf(topColor, botColor)))
                .border(1.4.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(15.dp)),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            Icon(leftIcon, null, tint = textColor, modifier = Modifier.size(15.dp))
            Spacer(Modifier.width(7.dp))
            Text(
                text = label,
                color = textColor,
                fontFamily = AppFont,
                fontWeight = FontWeight.ExtraBold,
                fontSize = 13.5.sp,
                letterSpacing = 0.3.sp,
            )
            Spacer(Modifier.width(7.dp))
            Icon(rightIcon, null, tint = textColor, modifier = Modifier.size(15.dp))
        }
    }
}

@Composable
fun PurplePillButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    height: Dp = 42.dp,
    topColor: Color = Color(0xFF9E54FF),
    botColor: Color = Color(0xFF7020CA),
    icon: ImageVector? = null,
) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.96f else 1f, tween(90), label = "pillBtn")
    val lipColor = Color(
        red = (botColor.red * 0.62f).coerceIn(0f, 1f),
        green = (botColor.green * 0.62f).coerceIn(0f, 1f),
        blue = (botColor.blue * 0.62f).coerceIn(0f, 1f),
        alpha = 1f,
    )
    val shape = RoundedCornerShape(14.dp)

    Box(
        modifier = modifier
            .scale(scale)
            .height(height + 4.dp)
            .clickable(interactionSource = src, indication = null, onClick = onClick),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .align(Alignment.BottomCenter)
                .clip(shape)
                .background(lipColor)
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(height)
                .align(Alignment.TopCenter)
                .offset(y = if (pressed) 2.dp else 0.dp)
                .clip(shape)
                .background(Brush.verticalGradient(listOf(topColor, botColor)))
                .border(1.4.dp, Color.White.copy(alpha = 0.28f), shape)
                .padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            if (icon != null) {
                Icon(icon, null, tint = Color.White, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
            }
            Text(
                text = label,
                color = Color.White,
                fontFamily = AppFont,
                fontWeight = FontWeight.ExtraBold,
                fontSize = 13.5.sp,
                maxLines = 1,
            )
        }
    }
}

@Composable
fun WavyProgressBar(
    progress: Float,
    modifier: Modifier = Modifier,
    height: Dp = 8.dp,
) {
    val animProgress by animateFloatAsState(
        targetValue = progress.coerceIn(0f, 1f),
        animationSpec = tween(220),
        label = "barProgress",
    )
    val inf = rememberInfiniteTransition(label = "wave")
    val phase by inf.animateFloat(
        initialValue = 0f,
        targetValue = (2f * PI).toFloat(),
        animationSpec = infiniteRepeatable(tween(900, easing = LinearEasing)),
        label = "wavePhase",
    )

    Canvas(modifier = modifier.height(height)) {
        val r = size.height * 0.5f
        drawRoundRect(
            color = BrandColors.SurfaceLight.copy(alpha = 0.45f),
            cornerRadius = CornerRadius(r, r),
        )
        if (animProgress > 0.002f) {
            val baseW = (size.width * animProgress).coerceAtLeast(size.height)
            val amp = size.height * 0.14f * (1f - animProgress)
            val w = (baseW + sin(phase) * amp).coerceIn(size.height, size.width)
            drawRoundRect(
                brush = Brush.horizontalGradient(listOf(BrandColors.Purple, BrandColors.PurpleBright)),
                size = Size(w, size.height),
                cornerRadius = CornerRadius(r, r),
            )
        }
    }
}

@Composable
fun CreamRibbonModal(
    title: String,
    onDismiss: (() -> Unit)? = null,
    bannerWidth: Dp = 176.dp,
    ribTop: Color = BrandColors.PurpleRibTop,
    ribBot: Color = BrandColors.PurpleRibBot,
    ribTail: Color = BrandColors.PurpleRibTail,
    content: @Composable ColumnScope.() -> Unit,
) {
    val backdropSrc = remember { MutableInteractionSource() }
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.84f))
            .clickable(interactionSource = backdropSrc, indication = null) {
                onDismiss?.invoke()
            }
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 24.dp, vertical = 28.dp),
        contentAlignment = Alignment.Center,
    ) {
        val cardSrc = remember { MutableInteractionSource() }
        val maxCardH = (maxHeight * 0.78f).coerceAtLeast(220.dp)
        Box(
            modifier = Modifier
                .widthIn(max = 315.dp)
                .fillMaxWidth()
                .clickable(interactionSource = cardSrc, indication = null) {},
            contentAlignment = Alignment.TopCenter,
        ) {
            Surface(
                modifier = Modifier
                    .padding(top = 18.dp)
                    .fillMaxWidth()
                    .heightIn(max = maxCardH - 18.dp),
                shape = RoundedCornerShape(24.dp),
                color = BrandColors.CreamBg,
                shadowElevation = 18.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 14.dp, end = 14.dp, top = 26.dp, bottom = 14.dp),
                    content = content,
                )
            }

            RibbonHeader(
                title = title,
                bannerWidth = bannerWidth,
                height = 35.dp,
                fontSize = 14.sp,
                topColor = ribTop,
                botColor = ribBot,
                tailColor = ribTail,
            )
        }
    }
}

@Composable
fun CreamToggleCard(
    label: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = BrandColors.CreamInner,
        border = BorderStroke(1.2.dp, BrandColors.CreamBorder),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { onCheckedChange(!checked) }
                .padding(horizontal = 10.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = label,
                color = BrandColors.TextDark,
                fontFamily = AppFont,
                fontWeight = FontWeight.Bold,
                fontSize = 12.sp,
                modifier = Modifier.weight(1f),
            )
            Switch(
                checked = checked,
                onCheckedChange = onCheckedChange,
                modifier = Modifier.scale(0.84f),
                colors = SwitchDefaults.colors(
                    checkedThumbColor = Color.White,
                    checkedTrackColor = Color(0xFF7E38E6),
                    uncheckedThumbColor = Color.White,
                    uncheckedTrackColor = Color(0xFFD6CBE6),
                    uncheckedBorderColor = Color.Transparent,
                ),
            )
        }
    }
}

@Composable
fun CreamActionCard(
    icon: ImageVector,
    label: String,
    onClick: () -> Unit,
    tint: Color = BrandColors.TextDark,
    borderColor: Color = BrandColors.CreamBorder,
    bgColor: Color = BrandColors.CreamInner,
) {
    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick),
        shape = RoundedCornerShape(12.dp),
        color = bgColor,
        border = BorderStroke(1.2.dp, borderColor),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp, vertical = 9.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(icon, null, tint = tint, modifier = Modifier.size(16.dp))
            Spacer(Modifier.width(8.dp))
            Text(
                text = label,
                color = tint,
                fontFamily = AppFont,
                fontWeight = FontWeight.Bold,
                fontSize = 12.sp,
                modifier = Modifier.weight(1f),
            )
            Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = BrandColors.TextSubDark, modifier = Modifier.size(18.dp))
        }
    }
}
