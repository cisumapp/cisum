package aaravgupta.cisum.ui.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.unit.dp

/**
 * cisum's own glyphs, drawn to sit where iOS uses an SF Symbol: same metaphor, proportions and
 * weight. SF Symbols themselves may not ship outside Apple's platforms, so none of this is their
 * artwork. Every glyph fills about 22 of its 24 units on the longer side.
 */
object CisumIcons {
    private class P(val d: String, val fill: Boolean, val stroke: Float, val evenOdd: Boolean = false, val alpha: Float = 1f)

    private fun f(d: String, alpha: Float = 1f) = P(d, true, 0f, alpha = alpha)
    private fun eo(d: String) = P(d, true, 0f, evenOdd = true)
    private fun s(d: String, w: Float = 1.9f, alpha: Float = 1f) = P(d, false, w, alpha = alpha)
    /** Filled with its corners rounded by a stroke of the same ink. */
    private fun r(d: String, w: Float) = P(d, true, w)

    private fun icon(name: String, vararg paths: P, mirror: Boolean = false): ImageVector =
        ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f, autoMirror = mirror).apply {
            val ink = SolidColor(Color.Black)
            paths.forEach {
                addPath(
                    addPathNodes(it.d),
                    pathFillType = if (it.evenOdd) PathFillType.EvenOdd else PathFillType.NonZero,
                    fill = if (it.fill) ink else null, fillAlpha = it.alpha,
                    stroke = if (it.stroke > 0f) ink else null, strokeAlpha = it.alpha,
                    strokeLineWidth = it.stroke, strokeLineCap = StrokeCap.Round, strokeLineJoin = StrokeJoin.Round,
                )
            }
        }.build()

    private fun circle(x: Float, y: Float, r: Float) = "M${x - r},${y}a$r,$r 0 1,0 ${2 * r},0a$r,$r 0 1,0 ${-2 * r},0Z"
    private const val NOTE = "M18.9,2.2L11.7,4.1Q10.6,4.4 10.6,5.5V14.9Q9.8,14.6 8.6,14.8C6.2,15.2 4.7,16.9 4.9,18.8C5.1,20.7 6.9,21.7 9,21.3C11.2,20.9 12.5,19.3 12.5,17V9.3L18.6,7.7Q19.6,7.4 19.6,6.3V2.8Q19.6,2 18.9,2.2Z"
    private const val STAR = "M12,2.3L14.8,8.9L22,9.5L16.5,14.2L18.2,21.2L12,17.4L5.8,21.2L7.5,14.2L2,9.5L9.2,8.9Z"

    val House = icon("house",
        s("M1.9,12L10.9,4.1Q12,3.2 13.1,4.1L22.1,12", 1.9f),
        f("M16.9,3.6H19.3V9.2L16.9,7.1Z"),
        eo("M4.3,13.1L12,6.4L19.7,13.1V20.2Q19.7,22 17.9,22H6.1Q4.3,22 4.3,20.2ZM9.6,20.3H14.4V15.6Q14.4,14.8 13.6,14.8H10.4Q9.6,14.8 9.6,15.6Z"),
    )
    val Globe = icon("globe", f("M8.59,1.96L7.24,2.53L6.25,3.09L5.46,3.66L4.80,4.22L4.23,4.79L3.74,5.35L3.32,5.92L2.95,6.48L6.87,6.48L7.07,5.92L7.29,5.35L7.54,4.79L7.84,4.22L8.18,3.66L8.59,3.09L9.10,2.53L9.81,1.96ZM10.65,1.96L9.94,2.53L9.43,3.09L9.02,3.66L8.68,4.22L8.38,4.79L8.13,5.35L7.91,5.92L7.71,6.48L11.58,6.48L11.58,5.92L11.58,5.35L11.58,4.79L11.58,4.22L11.58,3.66L11.58,3.09L11.58,2.53L11.58,1.96ZM12.42,1.96L12.42,2.53L12.42,3.09L12.42,3.66L12.42,4.22L12.42,4.79L12.42,5.35L12.42,5.92L12.42,6.48L16.29,6.48L16.09,5.92L15.87,5.35L15.62,4.79L15.32,4.22L14.98,3.66L14.57,3.09L14.06,2.53L13.35,1.96ZM14.19,1.96L14.90,2.53L15.41,3.09L15.82,3.66L16.16,4.22L16.46,4.79L16.71,5.35L16.93,5.92L17.13,6.48L21.05,6.48L20.68,5.92L20.26,5.35L19.77,4.79L19.20,4.22L18.54,3.66L17.75,3.09L16.76,2.53L15.41,1.96ZM2.49,7.32L2.27,7.79L2.08,8.27L1.91,8.74L1.77,9.21L1.66,9.69L1.56,10.16L1.49,10.63L1.44,11.11L1.41,11.58L6.07,11.58L6.09,11.11L6.11,10.63L6.15,10.16L6.20,9.69L6.26,9.21L6.34,8.74L6.42,8.27L6.52,7.79L6.63,7.32ZM7.47,7.32L7.36,7.79L7.26,8.27L7.18,8.74L7.10,9.21L7.04,9.69L6.99,10.16L6.95,10.63L6.93,11.11L6.91,11.58L11.58,11.58L11.58,11.11L11.58,10.63L11.58,10.16L11.58,9.69L11.58,9.21L11.58,8.74L11.58,8.27L11.58,7.79L11.58,7.32ZM12.42,7.32L12.42,7.79L12.42,8.27L12.42,8.74L12.42,9.21L12.42,9.69L12.42,10.16L12.42,10.63L12.42,11.11L12.42,11.58L17.09,11.58L17.07,11.11L17.05,10.63L17.01,10.16L16.96,9.69L16.90,9.21L16.82,8.74L16.74,8.27L16.64,7.79L16.53,7.32ZM17.37,7.32L17.48,7.79L17.58,8.27L17.66,8.74L17.74,9.21L17.80,9.69L17.85,10.16L17.89,10.63L17.91,11.11L17.93,11.58L22.59,11.58L22.56,11.11L22.51,10.63L22.44,10.16L22.34,9.69L22.23,9.21L22.09,8.74L21.92,8.27L21.73,7.79L21.51,7.32ZM1.41,12.42L1.44,12.89L1.49,13.37L1.56,13.84L1.66,14.31L1.77,14.79L1.91,15.26L2.08,15.73L2.27,16.21L2.49,16.68L6.63,16.68L6.52,16.21L6.42,15.73L6.34,15.26L6.26,14.79L6.20,14.31L6.15,13.84L6.11,13.37L6.09,12.89L6.07,12.42ZM6.91,12.42L6.93,12.89L6.95,13.37L6.99,13.84L7.04,14.31L7.10,14.79L7.18,15.26L7.26,15.73L7.36,16.21L7.47,16.68L11.58,16.68L11.58,16.21L11.58,15.73L11.58,15.26L11.58,14.79L11.58,14.31L11.58,13.84L11.58,13.37L11.58,12.89L11.58,12.42ZM12.42,12.42L12.42,12.89L12.42,13.37L12.42,13.84L12.42,14.31L12.42,14.79L12.42,15.26L12.42,15.73L12.42,16.21L12.42,16.68L16.53,16.68L16.64,16.21L16.74,15.73L16.82,15.26L16.90,14.79L16.96,14.31L17.01,13.84L17.05,13.37L17.07,12.89L17.09,12.42ZM17.93,12.42L17.91,12.89L17.89,13.37L17.85,13.84L17.80,14.31L17.74,14.79L17.66,15.26L17.58,15.73L17.48,16.21L17.37,16.68L21.51,16.68L21.73,16.21L21.92,15.73L22.09,15.26L22.23,14.79L22.34,14.31L22.44,13.84L22.51,13.37L22.56,12.89L22.59,12.42ZM2.95,17.52L3.32,18.08L3.74,18.65L4.23,19.21L4.80,19.78L5.46,20.34L6.25,20.91L7.24,21.47L8.59,22.04L9.81,22.04L9.10,21.47L8.59,20.91L8.18,20.34L7.84,19.78L7.54,19.21L7.29,18.65L7.07,18.08L6.87,17.52ZM7.71,17.52L7.91,18.08L8.13,18.65L8.38,19.21L8.68,19.78L9.02,20.34L9.43,20.91L9.94,21.47L10.65,22.04L11.58,22.04L11.58,21.47L11.58,20.91L11.58,20.34L11.58,19.78L11.58,19.21L11.58,18.65L11.58,18.08L11.58,17.52ZM12.42,17.52L12.42,18.08L12.42,18.65L12.42,19.21L12.42,19.78L12.42,20.34L12.42,20.91L12.42,21.47L12.42,22.04L13.35,22.04L14.06,21.47L14.57,20.91L14.98,20.34L15.32,19.78L15.62,19.21L15.87,18.65L16.09,18.08L16.29,17.52ZM17.13,17.52L16.93,18.08L16.71,18.65L16.46,19.21L16.16,19.78L15.82,20.34L15.41,20.91L14.90,21.47L14.19,22.04L15.41,22.04L16.76,21.47L17.75,20.91L18.54,20.34L19.20,19.78L19.77,19.21L20.26,18.65L20.68,18.08L21.05,17.52Z"))
    val Note = icon("note", f(NOTE))
    val NoteList = icon("noteList",
        s("M2,6.6H11M2,11H11M2,15.4H8.6", 1.4f, alpha = 0.72f),
        f("M22,2.4L16,4Q15,4.3 15,5.3V15Q14.3,14.8 13.4,14.9C11.4,15.3 10.2,16.7 10.3,18.4C10.5,20.1 12,21 13.8,20.6C15.7,20.3 16.8,18.9 16.8,16.9V9L21.7,7.7Q22.6,7.4 22.6,6.4V3Q22.6,2.2 22,2.4Z"),
    )
    val Search = icon("search", s(circle(9.9f, 9.9f, 7.6f), 1.9f), s("M15.8,15.8L21.6,21.6", 2.5f))
    val Close = icon("close", s("M3.4,3.4L20.6,20.6M20.6,3.4L3.4,20.6", 2f))
    val CloseCircle = icon("closeCircle", eo(circle(12f, 12f, 10.8f) + "M7.3,8.6L8.6,7.3L12,10.7L15.4,7.3L16.7,8.6L13.3,12L16.7,15.4L15.4,16.7L12,13.3L8.6,16.7L7.3,15.4L10.7,12Z"))
    val Play = icon("play", r("M5.2,3.2V20.8L20.6,12Z", 2.6f))
    val Pause = icon("pause", r("M5.8,3.4H8.2V20.6H5.8ZM15.8,3.4H18.2V20.6H15.8Z", 2.2f))
    val Backward = icon("backward", r("M11.2,7V17L2.3,12ZM22,7V17L13.1,12Z", 1.8f))
    val Forward = icon("forward", r("M12.8,7V17L21.7,12ZM2,7V17L10.9,12Z", 1.8f))
    val Ellipsis = icon("ellipsis", f(circle(3.4f, 12f, 2.1f) + circle(12f, 12f, 2.1f) + circle(20.6f, 12f, 2.1f)))
    val ChevronRight = icon("chevronRight", s("M8,3.2L16.8,12L8,20.8", 2.6f), mirror = true)
    val ChevronLeft = icon("chevronLeft", s("M16,3.2L7.2,12L16,20.8", 2.4f), mirror = true)
    val ChevronUpDown = icon("chevronUpDown", s("M6.6,8.6L12,3.2L17.4,8.6M6.6,15.4L12,20.8L17.4,15.4", 2.3f))
    val Shuffle = icon("shuffle", s("M1.6,7H4.8Q6.6,7 7.8,8.5L13.4,15.5Q14.6,17 16.4,17H18.4M1.6,17H4.8Q6.6,17 7.8,15.5L8.9,14.1M12.3,9.9L13.4,8.5Q14.6,7 16.4,7H18.4", 1.9f), r("M18,4.4V9.6L22,7ZM18,14.4V19.6L22,17Z", 1f))
    private const val LOOP = "M3,11.4V10.4Q3,6.4 7,6.4H19.8M21,12.6V13.6Q21,17.6 17,17.6H4.2M17,3L20.6,6.4L17,9.8M7,14.2L3.4,17.6L7,21"
    val Repeat = icon("repeat", s(LOOP))
    val RepeatOne = icon("repeatOne", s("M3,11.4V10.4Q3,6.4 7,6.4H14.4M21,12.6V13.6Q21,17.6 17,17.6H4.2M11.6,3L15.2,6.4L11.6,9.8M7,14.2L3.4,17.6L7,21"), s("M19,4.6L21,3.2V9.8", 1.8f))
    val Infinity = icon("infinity", s("M12,12C10,9 8.4,7.2 6.2,7.2A4.8,4.8 0 0,0 6.2,16.8C8.4,16.8 10,15 12,12C14,9 15.6,7.2 17.8,7.2A4.8,4.8 0 0,1 17.8,16.8C15.6,16.8 14,15 12,12Z", 2.1f))
    val Star = icon("star", s(STAR, 1.6f))
    val StarFill = icon("starFill", r(STAR, 1.6f))
    val StarSlash = icon("starSlash", s(STAR, 1.6f), s("M3,2.6L21,21.6", 1.7f))
    val HeartFill = icon("heartFill", r("M12,20.6C5.6,16.4 2.4,12.6 2.4,8.7C2.4,5.8 4.5,3.8 7.1,3.8C9.2,3.8 11,5 12,6.9C13,5 14.8,3.8 16.9,3.8C19.5,3.8 21.6,5.8 21.6,8.7C21.6,12.6 18.4,16.4 12,20.6Z", 1f))
    val QuoteBubble = icon("quoteBubble",
        s("M5.2,2.9H18.8Q22.3,2.9 22.3,6.4V13.8Q22.3,17.3 18.8,17.3H11.8L7.4,21.2V17.3H5.2Q1.7,17.3 1.7,13.8V6.4Q1.7,2.9 5.2,2.9Z", 1.7f),
        f(circle(8.7f, 9.2f, 1.9f) + circle(15f, 9.2f, 1.9f)), s("M10,9.6Q10,12 7.8,13.1M16.3,9.6Q16.3,12 14.1,13.1", 1.2f),
    )
    val ListBullet = icon("listBullet", s("M8,5.2H21.6M8,12H21.6M8,18.8H21.6", 1.9f), f(circle(3.2f, 5.2f, 1.5f) + circle(3.2f, 12f, 1.5f) + circle(3.2f, 18.8f, 1.5f)))
    val AirPlayAudio = icon("airPlayAudio",
        r("M12,15L18,21.6H6Z", 1.4f),
        s("M5.2,18.2A10.2,10.2 0 1,1 18.8,18.2M7.7,15.2A6.4,6.4 0 1,1 16.3,15.2M10.1,12.5A2.7,2.7 0 1,1 13.9,12.5", 1.6f),
    )
    val Lines = icon("lines", s("M2.4,6.4H21.6M2.4,12H21.6M2.4,17.6H21.6", 1.9f))
    val Explicit = icon("explicit", eo("M5.6,1.2H18.4Q22.8,1.2 22.8,5.6V18.4Q22.8,22.8 18.4,22.8H5.6Q1.2,22.8 1.2,18.4V5.6Q1.2,1.2 5.6,1.2ZM8.2,6.2V17.8H16V15.9H10.4V12.8H15.4V11H10.4V8.1H16V6.2Z"))
    val Clock = icon("clock", s(circle(12f, 12f, 9.8f), 1.7f), s("M12,6.2V12.4H7.6", 1.7f))
    val Stack = icon("stack", s("M5.4,8.6H18.6Q21.2,8.6 21.2,11.2V19Q21.2,21.6 18.6,21.6H5.4Q2.8,21.6 2.8,19V11.2Q2.8,8.6 5.4,8.6ZM5.2,5.4H18.8M7.4,2.4H16.6", 1.7f))
    val Mic = icon("mic", s("M13.4,9.2L4,18.8Q3,20 4,20.8Q5,21.6 6.2,20.4L15.4,11M12.2,5.2L18.8,11.8M12.2,5.2A4.9,4.9 0 1,1 18.8,11.8A4.9,4.9 0 0,1 12.2,5.2Z", 1.7f))
    val Check = icon("check", s("M3.6,13.2L9.2,19.6L20.4,4.4", 2.4f))
    val CheckCircle = icon("checkCircle", eo(circle(12f, 12f, 10.8f) + "M10.8,17.6L6.4,12.6L7.9,11.3L10.7,14.5L16,6.8L17.7,7.9Z"))
    val Circle = icon("circle", s(circle(12f, 12f, 9.9f), 1.7f))
    val PlusCircle = icon("plusCircle", eo(circle(12f, 12f, 10.8f) + "M11.1,6.6H12.9V11.1H17.4V12.9H12.9V17.4H11.1V12.9H6.6V11.1H11.1Z"))
    val Share = icon("share", s("M8.2,8.6H6.6Q4.2,8.6 4.2,11V19.4Q4.2,21.8 6.6,21.8H17.4Q19.8,21.8 19.8,19.4V11Q19.8,8.6 17.4,8.6H15.8M12,14.6V2.4M8.4,5.8L12,2.2L15.6,5.8", 1.7f))
    val ListPlus = icon("listPlus", s("M9.6,7.4H21.8M9.6,12.8H21.8M9.6,18.2H21.8M4.4,2.6V9.4M1,6H7.8", 1.7f))
    val PlayNext = icon("playNext", s("M9.6,7H21.8M9.6,12.6H21.8M9.6,18.2H21.8M1.4,12.2V6.6Q1.4,4.6 3.4,4.6H6.6M4.6,2L7,4.6L4.6,7.2", 1.7f))
    val PlayLast = icon("playLast", s("M9.6,5.8H21.8M9.6,11.4H21.8M9.6,17H21.8M1.4,11.8V17.4Q1.4,19.4 3.4,19.4H6.6M4.6,16.8L7,19.4L4.6,22", 1.7f))
    val Trash = icon("trash", s("M3,5.8H21M8.4,5.6V4.2Q8.4,2.4 10.2,2.4H13.8Q15.6,2.4 15.6,4.2V5.6M5,6L5.9,19.6Q6,21.6 8,21.6H16Q18,21.6 18.1,19.6L19,6M9.4,9.8L9.8,17.6M14.6,9.8L14.2,17.6", 1.6f))
    val ArrowRight = icon("arrowRight", s("M2.6,12H21M14,5L21,12L14,19", 2f))
    val Plus = icon("plus", s("M12,3V21M3,12H21", 2.2f))
    val Pencil = icon("pencil", s("M4.4,16.4L17,3.8Q18.2,2.6 19.4,3.8L20.2,4.6Q21.4,5.8 20.2,7L7.6,19.6L3,21ZM15,5.8L18.2,9", 1.6f))
    val Refresh = icon("refresh", s("M20.6,12A8.6,8.6 0 1,1 16.6,4.8L18.4,6M18.8,2V6.4H14.2", 1.8f))
    val Sort = icon("sort", s("M7.2,20.4V4M2.8,8L7.2,3.6L11.6,8M16.8,3.6V20M12.4,16L16.8,20.4L21.2,16", 1.8f))
    val Person = icon("person", f(circle(12f, 7f, 5f) + "M12,13.6C17.4,13.6 21.4,17 21.4,20.2Q21.4,22 19.6,22H4.4Q2.6,22 2.6,20.2C2.6,17 6.6,13.6 12,13.6Z"))
    val PersonPlus = icon("personPlus",
        s("M18.4,14.6V22M14.7,18.3H22.1M11.8,20.9A9.4,9.4 0 1,1 20.8,11.4M5,17.8Q7.4,14 11.4,14.2", 1.6f), f(circle(11.4f, 8.8f, 3.3f)))
    val Warning = icon("warning", s("M10.4,3.4Q12,0.9 13.6,3.4L22,18Q23.2,21 20.2,21H3.8Q0.8,21 2,18ZM12,8V13.6", 1.8f), f(circle(12f, 17.2f, 1.2f)))
    val WifiWarning = icon("wifiWarning", s("M1.6,9.2Q12,-0.6 22.4,9.2M5,13Q8.4,9.9 11,9.7M19,13Q16.6,10.7 15.2,10.3M8.6,16.6Q9.6,15.7 10.8,15.4M13.2,11V17", 2f), f(circle(13.2f, 20.8f, 1.4f)))
    val MusicHouse = icon("musicHouse",
        s("M1.6,11.6L12,2.6L22.4,11.6M4.4,10.6V19.6Q4.4,21.6 6.4,21.6H17.6Q19.6,21.6 19.6,19.6V10.6", 1.5f),
        f("M15.2,8.4L11.4,9.4Q10.8,9.6 10.8,10.2V15.1C9.2,14.9 8,15.9 8.1,17.1C8.2,18.3 9.3,18.8 10.4,18.6C11.6,18.4 12.1,17.5 12.1,16.2V12.1L15,11.3Q15.6,11.1 15.6,10.5V8.8Q15.6,8.3 15.2,8.4Z"))
    val Copy = icon("copy", s("M9.4,6.6H18.8Q21,6.6 21,8.8V19.4Q21,21.6 18.8,21.6H9.4Q7.2,21.6 7.2,19.4V8.8Q7.2,6.6 9.4,6.6ZM4.4,17H4.8M4.2,17Q3,16.6 3,15V4.6Q3,2.4 5.2,2.4H14.4Q16,2.4 16.4,3.8", 1.7f))
    val Compass = icon("compass", s(circle(12f, 12f, 10f), 1.7f), eo("M17.4,6.6L13.8,13.8L6.6,17.4L10.2,10.2Z" + circle(12f, 12f, 1.3f)))
    val PlayRectangle = icon("playRectangle", eo("M4.6,3.6H19.4Q23,3.6 23,7.2V16.8Q23,20.4 19.4,20.4H4.6Q1,20.4 1,16.8V7.2Q1,3.6 4.6,3.6ZM9.4,7.8V16.2L16.6,12Z"))
    val DocSearch = icon("docSearch", s("M19,9V8.2L13,2.2H6.2Q4,2.2 4,4.4V19.6Q4,21.8 6.2,21.8H10M12.8,2.4V6.6Q12.8,8.4 14.6,8.4H18.8M7.2,8H9.6M7.2,12H10M18.6,18.8L21.6,21.8", 1.6f), s(circle(15.8f, 16f, 3.7f), 1.6f))
    val Palette = icon("palette",
        s("M10.6,3.4C16.8,2.4 22.2,5.6 22.4,10C22.6,13.2 19.4,13.6 17.4,13.8C15.4,14 15.6,15.6 15.8,17C16,19.2 14,20.6 11,20.6C5.6,20.6 1.6,17.2 1.6,12.4C1.6,7.8 5.4,4.2 10.6,3.4Z", 1.7f),
        f(circle(6.2f, 13f, 1.5f) + circle(7.6f, 8.9f, 1.5f) + circle(11.8f, 7f, 1.5f) + circle(16.4f, 8.4f, 1.5f)), s(circle(11.2f, 16.2f, 1.6f), 1.3f))
    val Waveform = icon("waveform", s("M2.4,10V14M5.6,7.4V16.6M8.8,10V14M12,3V21M15.2,7V17M18.4,5V19M21.6,10V14", 1.7f))
    val EarBuds = icon("earBuds",
        f("M2,6.6C2,4 4.4,2.8 6.8,3.4C9.2,4 10.4,5.6 10.4,8V19.6Q10.4,21 9,21H8.6Q7.2,21 7.2,19.6V11.6C4.2,11.6 2,9.8 2,6.6ZM22,6.6C22,4 19.6,2.8 17.2,3.4C14.8,4 13.6,5.6 13.6,8V19.6Q13.6,21 15,21H15.4Q16.8,21 16.8,19.6V11.6C19.8,11.6 22,9.8 22,6.6Z"))
    val Antenna = icon("antenna", s("M12,11V21.4M8.2,13A4.6,4.6 0 0,1 8.2,6.2M15.8,13A4.6,4.6 0 0,0 15.8,6.2M4.8,16.2A9.2,9.2 0 0,1 4.8,3M19.2,16.2A9.2,9.2 0 0,0 19.2,3", 1.7f), f(circle(12f, 9.6f, 2f)))
    val Speaker = icon("speaker", s("M2,9.4Q2,8.4 3,8.4H6L10.4,4.4Q11.6,3.6 11.6,5V19Q11.6,20.4 10.4,19.6L6,15.6H3Q2,15.6 2,14.6ZM15,8.6A5.4,5.4 0 0,1 15,15.4M18.4,5.6A10,10 0 0,1 18.4,18.4", 1.7f))
    val Stethoscope = icon("stethoscope", s("M5.2,3H3.4Q2.2,3 2.3,4.4C2.6,9 4,13 7.2,13C10.4,13 11.8,9 12.1,4.4Q12.2,3 11,3H9.2M7.2,13V16A4.8,4.8 0 0,0 16.4,17.4C17,15 14.8,13.6 15.6,11.4C16.6,8.8 20.4,9.4 20.4,13V14.6", 1.7f), s(circle(20.4f, 16.6f, 1.9f), 1.6f))
    val Sliders = icon("sliders", s("M4.6,2.6V11M4.6,16.6V21.4M12,2.6V5M12,10.6V21.4M19.4,2.6V11M19.4,16.6V21.4", 1.7f), s(circle(4.6f, 13.8f, 2.4f) + circle(12f, 7.8f, 2.4f) + circle(19.4f, 13.8f, 2.4f), 1.7f))
}
