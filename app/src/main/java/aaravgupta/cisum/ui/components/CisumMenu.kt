package aaravgupta.cisum.ui.components

import aaravgupta.cisum.ui.theme.Cisum
import aaravgupta.cisum.ui.theme.IOSFont
import aaravgupta.cisum.ui.theme.Text
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp

/** An iOS 26 menu: a 250 wide panel with 30 pt corners, symbols leading, 17 pt titles. */
@Composable
fun CisumMenu(expanded: Boolean, onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(30.dp)
    DropdownMenu(
        expanded, onDismiss,
        modifier = Modifier.glassPanel(shape).width(250.dp),
        shape = shape,
        containerColor = Color.Transparent,
        shadowElevation = 5.dp,
        content = content,
    )
}

@Composable
fun CisumMenuItem(title: String, icon: ImageVector? = null, destructive: Boolean = false, onClick: () -> Unit) {
    val c = Cisum.colors
    val ink = if (destructive) c.textDestructive else c.textPrimary
    Row(
        Modifier.fillMaxWidth().rowClickable(onClick = onClick).heightIn(min = 42.dp).padding(horizontal = 20.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        // The symbol's column stays when there is none, so a checked choice lines up with the rest.
        Box(Modifier.width(32.dp)) { if (icon != null) Icon(icon, null, tint = ink, modifier = Modifier.size(20.dp)) }
        Text(title, style = IOSFont.body, color = ink)
    }
}

/** Between a menu's sections. */
@Composable
fun CisumMenuDivider() =
    Box(Modifier.padding(horizontal = 20.dp, vertical = 6.dp).fillMaxWidth().height(0.5.dp).background(Cisum.colors.separatorLine))
