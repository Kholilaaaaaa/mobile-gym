import 'package:flutter/material.dart';
import 'package:flutter_application_1/providers/theme_provider.dart';
import 'package:provider/provider.dart';
import 'package:flutter_application_1/theme/theme_provider.dart';

Widget pumpWithProviders(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(
        create: (_) => ThemeProvider(),
      ),
    ],
    child: MaterialApp(
      home: child,
    ),
  );
}
