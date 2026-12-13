import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The Measure flow's route; the Measure tab branch provides it.
const String measureRoutePath = '/measure';

/// Hands an order with no measurements to the Measure flow.
void openMeasure(BuildContext context) =>
    unawaited(GoRouter.of(context).push<void>(measureRoutePath));
