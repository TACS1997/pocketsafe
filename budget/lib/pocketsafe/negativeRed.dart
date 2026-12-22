import 'package:budget/colors.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';

/// PocketSafe option (Settings, on by default): amounts below zero in the expense red.
bool get psNegativeRed => appStateSettings["psNegativeRed"] != false;

Color psAmountColour(BuildContext context, num value, Color normal) =>
    psNegativeRed && value < -0.000001 ? getColor(context, "expenseAmount") : normal;
