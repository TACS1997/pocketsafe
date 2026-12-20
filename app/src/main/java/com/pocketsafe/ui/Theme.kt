package com.pocketsafe.ui

import android.os.Build
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Surface
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

private val Green = Color(0xFF2E7D5B)

/** Wallpaper colours on Android 12+, a green seed before; light/dark follows the phone. Big rounded cards like Cashew. */
@Composable
fun PocketTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val ctx = LocalContext.current
    val colors = when {
        Build.VERSION.SDK_INT >= 31 -> if (dark) dynamicDarkColorScheme(ctx) else dynamicLightColorScheme(ctx)
        dark -> darkColorScheme(primary = Color(0xFF8BD6B0), secondary = Color(0xFFF2B880))
        else -> lightColorScheme(primary = Green, secondary = Color(0xFFB4652A))
    }
    MaterialTheme(colorScheme = colors, shapes = Shapes(
        small = RoundedCornerShape(12.dp), medium = RoundedCornerShape(20.dp), large = RoundedCornerShape(28.dp),
    )) { Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background, content = content) }
}

private val ICONS: Map<String, ImageVector> = mapOf(
    "cart" to Icons.Default.ShoppingCart, "restaurant" to Icons.Default.Restaurant, "car" to Icons.Default.DirectionsCar,
    "fuel" to Icons.Default.LocalGasStation, "bus" to Icons.Default.DirectionsBus, "parking" to Icons.Default.LocalParking,
    "home" to Icons.Default.Home, "key" to Icons.Default.Key, "bolt" to Icons.Default.Bolt, "shield" to Icons.Default.Shield,
    "health" to Icons.Default.LocalHospital, "bag" to Icons.Default.ShoppingBag, "package" to Icons.Default.Inventory2,
    "shirt" to Icons.Default.Checkroom, "devices" to Icons.Default.Devices, "repeat" to Icons.Default.Autorenew,
    "movie" to Icons.Default.Movie, "games" to Icons.Default.SportsEsports, "pets" to Icons.Default.Pets,
    "gift" to Icons.Default.CardGiftcard, "school" to Icons.Default.School, "plane" to Icons.Default.Flight,
    "bank" to Icons.Default.AccountBalance, "category" to Icons.Default.Category, "work" to Icons.Default.Work,
    "swap" to Icons.Default.SwapHoriz, "undo" to Icons.AutoMirrored.Filled.Undo, "add" to Icons.Default.Add,
    "sport" to Icons.Default.FitnessCenter, "baby" to Icons.Default.ChildCare, "coffee" to Icons.Default.LocalCafe,
    "phone" to Icons.Default.PhoneAndroid, "check" to Icons.Default.Check, "beauty" to Icons.Default.Face, "savings" to Icons.Default.Savings,
)
val ICON_NAMES = ICONS.keys.toList()
fun iconFor(name: String): ImageVector = ICONS[name] ?: Icons.Default.Category

val PALETTE = listOf(0xFF43A047, 0xFFFB8C00, 0xFF1E88E5, 0xFF8D6E63, 0xFFE53935, 0xFF8E24AA, 0xFF3949AB, 0xFFD81B60,
    0xFF6D4C41, 0xFFF4511E, 0xFF00897B, 0xFF039BE5, 0xFF757575, 0xFF607D8B, 0xFF2E7D32, 0xFFFDD835)

/** The round coloured badge with a category's icon. */
@Composable
fun CatBadge(icon: String, color: Long, size: Dp = 40.dp) {
    Surface(Modifier.size(size), shape = CircleShape, color = Color(color).copy(alpha = 0.18f)) {
        Box(contentAlignment = Alignment.Center) { Icon(iconFor(icon), null, Modifier.size(size * 0.55f), tint = Color(color)) }
    }
}

val MaterialTheme.moneyIn: Color @Composable get() = if (isSystemInDarkTheme()) Color(0xFF81C995) else Color(0xFF1E8E3E)
