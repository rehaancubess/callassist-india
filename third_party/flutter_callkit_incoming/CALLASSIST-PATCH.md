# Local compatibility patch

Vendored from pub.dev flutter_callkit_incoming 3.1.5 (MIT).
Android now uses Coil 2.4.0, matching RevenueCat purchases-ui, and delegates the avatar transformation to Coil's CircleCropTransformation. This resolves the missing BitmapPool class and the incompatible Coil 1 Transformation interface at runtime. Dart and iOS source are unchanged. Remove this override when an upstream release supports Coil 2.

Removed the pubspec screenshot entry because the upstream example image is not part of this vendored source. This fixes the analyzer warning without changing plugin behavior.
