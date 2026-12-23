package aaravgupta.cisum.ui.screens.player

import aaravgupta.cisum.R
import aaravgupta.cisum.ui.components.CisumButton
import aaravgupta.cisum.ui.components.CisumSheet
import aaravgupta.cisum.ui.components.ImageColorExtractor
import aaravgupta.cisum.ui.screens.search.SegmentedPicker
import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.Text
import aaravgupta.cisum.ui.theme.sf
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import aaravgupta.cisum.data.model.Track
import aaravgupta.cisum.service.toRef
import aaravgupta.cisum.ui.components.cisumLink
import aaravgupta.cisum.ui.theme.IOSFont
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.core.graphics.drawable.toBitmap
import coil.imageLoader
import coil.request.ImageRequest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.roundToInt

/**
 * Stage/LyricCard.swift: lyric lines as a picture to share: the cover with its record sliding out,
 * the lines, and cisum's name, on a colour from the artwork.
 */
data class LyricCardContent(val lines: List<String>, val track: Track?) {
    val title get() = track?.title.orEmpty()
    val artist get() = track?.artist.orEmpty()
    val artworkUrl get() = track?.artworkUrl
}

private enum class CardFormat(val label: String) { Story("Story"), Card("Card") }

@Composable
private fun LyricCard(content: LyricCardContent, artwork: ImageBitmap?, color: Color) {
    val c = Cisum.colors
    // Legibility.swift: the ink comes from the card's own brightness, not the system appearance.
    val ink = if (color.red * 0.299f + color.green * 0.587f + color.blue * 0.114f > 125 / 255f) c.cardInk else c.cardPaper
    val length = content.lines.sumOf { it.length }
    Column(
        Modifier.width(312.dp).clip(RoundedCornerShape(28.dp)).background(color).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(22.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.size(86.dp, 64.dp), contentAlignment = Alignment.CenterStart) {
                Box(Modifier.offset(x = 24.dp).size(60.dp).background(c.cardInk, CircleShape)) {
                    for (layer in listOf(R.drawable.vinyl_center, R.drawable.vinyl_grooves, R.drawable.vinyl_overlay)) {
                        Image(painterResource(layer), null, Modifier.fillMaxSize())
                    }
                }
                val cover = Modifier.size(64.dp).shadow(4.dp, RoundedCornerShape(8.dp)).background(c.cardInk)
                if (artwork != null) Image(artwork, null, cover, contentScale = ContentScale.Crop) else Box(cover)
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(content.title, style = sf(17f, FontWeight.Bold), color = ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(content.artist, style = sf(14f, FontWeight.Medium), color = ink.copy(alpha = 0.7f), maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // Smaller as the lines get longer, so six long lines still fit a story.
            val size = when { length < 70 -> 28f; length < 140 -> 24f; length < 210 -> 20f; else -> 17f }
            content.lines.forEach { Text(it, style = sf(size, FontWeight.ExtraBold), color = ink) }
        }
        Text("cisum", style = sf(15f, FontWeight.ExtraBold), color = ink.copy(alpha = 0.7f))
    }
}

/** The card on a 9:16 page of its own artwork, blurred, for stories. */
@Composable
private fun LyricStory(content: LyricCardContent, artwork: ImageBitmap?, color: Color) {
    Box(Modifier.requiredSize(360.dp, 640.dp).clipToBounds().background(color), contentAlignment = Alignment.Center) {
        // Blur needs Android 12; before that the page is the card's colour, darker.
        if (artwork != null && android.os.Build.VERSION.SDK_INT >= 31) {
            Image(artwork, null, Modifier.fillMaxSize().blur(40.dp), contentScale = ContentScale.Crop)
        }
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.35f)))
        LyricCard(content, artwork, color)
    }
}

@Composable
fun LyricCardSheet(content: LyricCardContent, onDismiss: () -> Unit) {
    val c = Cisum.colors
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var format by remember { mutableStateOf(CardFormat.Story) }
    var artwork by remember { mutableStateOf<ImageBitmap?>(null) }
    var colors by remember { mutableStateOf(listOf(c.cardInk, c.cardPaper)) }
    var color by remember { mutableStateOf(c.cardInk) }
    LaunchedEffect(content.artworkUrl) {
        val url = content.artworkUrl ?: return@LaunchedEffect
        // Not a hardware bitmap: the picture is copied out as pixels.
        val large = ImageColorExtractor.paletteUrl(url, 800)
        artwork = context.imageLoader.execute(ImageRequest.Builder(context).data(large).size(800).allowHardware(false).build())
            .drawable?.toBitmap()?.asImageBitmap()
        val palette = ImageColorExtractor.palette(context, url) ?: return@LaunchedEffect
        colors = (listOf(palette.background, palette.dominant) + c.cardInk + c.cardPaper).distinct()
        color = colors.first()
    }
    val picture = rememberGraphicsLayer()
    CisumSheet("Share lyrics", onDismiss) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(20.dp)) {
            Box(Modifier.width(260.dp)) { SegmentedPicker(CardFormat.entries, format, { it.label }) { format = it } }
            Box(Modifier.fillMaxWidth().height(400.dp), contentAlignment = Alignment.Center) {
                // Laid out at 3 px to the dp whatever the phone, so a story is 1080 px wide, then shrunk to fit.
                CompositionLocalProvider(LocalDensity provides Density(3f, 1f)) {
                    Box(
                        Modifier
                            .layout { measurable, limits ->
                                val placeable = measurable.measure(Constraints())
                                val scale = minOf(limits.maxWidth / placeable.width.toFloat(), limits.maxHeight / placeable.height.toFloat(), 1f)
                                layout((placeable.width * scale).roundToInt(), (placeable.height * scale).roundToInt()) {
                                    placeable.placeWithLayer(0, 0) {
                                        scaleX = scale; scaleY = scale
                                        transformOrigin = TransformOrigin(0f, 0f)
                                    }
                                }
                            }
                            .clip(RoundedCornerShape(if (format == CardFormat.Story) 30.dp else 28.dp))
                            .drawWithContent {
                                picture.record { this@drawWithContent.drawContent() }
                                drawLayer(picture)
                            },
                    ) {
                        if (format == CardFormat.Story) LyricStory(content, artwork, color) else LyricCard(content, artwork, color)
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                colors.forEachIndexed { index, option ->
                    Box(
                        Modifier
                            .size(42.dp)
                            .border(2.dp, if (option == color) c.textPrimary else Color.Transparent, CircleShape)
                            .clip(CircleShape)
                            .clickable { color = option }
                            .semantics { contentDescription = "Colour ${index + 1}"; selected = option == color }
                            .padding(4.dp)
                            .background(option, CircleShape)
                            .border(1.dp, c.separatorLine, CircleShape),
                    )
                }
            }
            val hasInstagram = remember { InstagramStory.isAvailable(context) }
            if (hasInstagram) Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                CisumButton("Instagram Story", {
                    scope.launch {
                        val uri = savePicture(context, picture.toImageBitmap().asAndroidBitmap())
                        val link = content.track?.let { cisumLink("link.song", "ref" to it.toRef().toString()) }
                        InstagramStory.share(context, uri, fillsStory = format == CardFormat.Story, color = color, link = link)
                    }
                }, Modifier.fillMaxWidth())
                Text(
                    "The song's link is copied too: paste it in a Link sticker so people can open it in cisum.",
                    style = IOSFont.footnote, color = c.textSecondary, textAlign = TextAlign.Center,
                )
            }
            CisumButton("Share", { scope.launch { sharePicture(context, savePicture(context, picture.toImageBitmap().asAndroidBitmap())) } }, Modifier.fillMaxWidth(), prominent = !hasInstagram)
        }
    }
}

private suspend fun savePicture(context: Context, picture: Bitmap): Uri = withContext(Dispatchers.IO) {
    val file = File(context.cacheDir, "shared/cisum lyrics.png").apply { parentFile?.mkdirs() }
    file.outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
    FileProvider.getUriForFile(context, "${context.packageName}.share", file)
}

private fun sharePicture(context: Context, uri: Uri) {
    val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    // The chooser's preview reads the picture through the clip.
    send.clipData = ClipData.newRawUri(null, uri)
    context.startActivity(Intent.createChooser(send, null))
}

/**
 * InstagramStory.swift, Meta's "Sharing to Stories": the picture goes to Instagram's story editor. Meta gives
 * apps no field for a link, so the song's link is copied, ready to paste into Instagram's own Link sticker.
 */
private object InstagramStory {
    /** cisum's Meta app, as registered at developers.facebook.com. Public, not a secret. */
    private const val APP_ID = "1757666288741863"
    private const val PACKAGE = "com.instagram.android"

    fun isAvailable(context: Context) = intent().setType("image/png").resolveActivity(context.packageManager) != null

    private fun intent() = Intent("com.instagram.share.ADD_TO_STORY").setPackage(PACKAGE).putExtra("source_application", APP_ID)

    /** A full 9:16 picture fills the story; anything smaller is a sticker on [color]. */
    fun share(context: Context, picture: Uri, fillsStory: Boolean, color: Color, link: String?) {
        if (link != null) context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("cisum", link))
        val intent = intent().addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (fillsStory) intent.setDataAndType(picture, "image/png")
        else {
            val hex = "#%06X".format(color.toArgb() and 0xFFFFFF)
            intent.setType("image/png").putExtra("interactive_asset_uri", picture)
                .putExtra("top_background_color", hex).putExtra("bottom_background_color", hex)
            context.grantUriPermission(PACKAGE, picture, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        runCatching { context.startActivity(intent) }
    }
}
