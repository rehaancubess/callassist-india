package com.hiennv.flutter_callkit_incoming.widgets

import coil.transform.CircleCropTransformation
import coil.transform.Transformation

// Share Coil 2 with RevenueCat UI and let Coil own bitmap lifetimes.
class CircleTransform : Transformation by CircleCropTransformation()
