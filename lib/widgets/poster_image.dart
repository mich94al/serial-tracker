import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

/// Wyświetla obrazek sieciowy z dyskowym cache (`CachedNetworkImage`)
/// oraz bezpiecznym placeholderem w trybie offline lub przy błędzie.
class AppCachedImage extends StatelessWidget {
  final String? imageUrl;
  final double width;
  final double height;
  final BorderRadius? borderRadius;
  final IconData fallbackIcon;
  final double fallbackIconSize;

  const AppCachedImage({
    super.key,
    required this.imageUrl,
    required this.width,
    required this.height,
    this.borderRadius,
    this.fallbackIcon = Icons.tv,
    this.fallbackIconSize = 28,
  });

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final Widget content = (url != null && url.isNotEmpty)
        ? CachedNetworkImage(
            imageUrl: url,
            width: width,
            height: height,
            fit: BoxFit.cover,
            placeholder: (_, _) => _fallback(context),
            errorWidget: (_, _, _) => _fallback(context),
          )
        : _fallback(context);

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: content,
      );
    }
    return content;
  }

  Widget _fallback(BuildContext context) {
    return Container(
      width: width,
      height: height,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Icon(
        fallbackIcon,
        size: fallbackIconSize,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
