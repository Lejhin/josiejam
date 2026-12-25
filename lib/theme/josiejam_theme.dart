import 'package:flutter/material.dart';

/// Farben und Typografie aus dem ursprünglichenmain-Branch
/// (Waldgrün / Elfenbein / Messing).
abstract final class JColors {
  static const bg = Color(0xFFE4E6DF);
  static const cardTop = Color(0xFFFBF8EF);
  static const cardBottom = Color(0xFFF4F1E7);
  static const line = Color(0xFFC7C1AD);
  static const text = Color(0xFF26352E);
  static const muted = Color(0xFF6D756E);
  static const forest = Color(0xFF24463E);
  static const brass = Color(0xFFC8AA68);
  static const primaryTop = Color(0xFF416B55);
  static const primaryBottom = Color(0xFF24483A);
  static const secondaryTop = Color(0xFFF8F4E8);
  static const secondaryBottom = Color(0xFFE6E8DF);
  static const menuTop = Color(0xFFF5F0E2);
  static const menuBottom = Color(0xFFE3E5DC);
  static const toastSuccessBg = Color(0xFFF1FBF4);
  static const toastSuccessFg = Color(0xFF276749);
  static const toastSuccessBorder = Color(0xFFA6D9B8);
  static const toastErrorBg = Color(0xFFFFF0EC);
  static const toastErrorFg = Color(0xFF8F2C23);
  static const toastErrorBorder = Color(0xFFE8B3A5);
}

abstract final class JTextStyles {
  static const brand = TextStyle(
    fontFamily: 'GreatVibes',
    fontSize: 34,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1,
    color: JColors.forest,
  );

  static const title = TextStyle(
    fontFamily: 'SpaceGrotesk',
    fontSize: 30,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    color: JColors.forest,
  );

  static const heading = TextStyle(
    fontFamily: 'SpaceGrotesk',
    fontSize: 22,
    fontWeight: FontWeight.w600,
    color: JColors.forest,
  );

  static const body = TextStyle(
    fontFamily: 'DMSans',
    fontSize: 15,
    color: JColors.text,
  );

  static const muted = TextStyle(
    fontFamily: 'DMSans',
    fontSize: 13,
    color: JColors.muted,
  );

  static const button = TextStyle(
    fontFamily: 'DMSans',
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.3,
  );
}

BoxDecoration cardDecoration() => BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [JColors.cardTop, JColors.cardBottom],
      ),
      border: Border.fromBorderSide(
        BorderSide(color: JColors.line, width: 1.5),
      ),
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0xFFC5C6B9),
          offset: Offset(6, 8),
        ),
        BoxShadow(
          color: Color(0x18233C2C),
          blurRadius: 42,
          offset: Offset(0, 18),
        ),
      ],
    );

/// Hintergrund mit den zwei weichen Radial-Gradients aus style.css.
BoxDecoration pageBackgroundDecoration() => const BoxDecoration(
      color: JColors.bg,
      gradient: RadialGradient(
        center: Alignment(-0.76, -0.8),
        radius: 0.75,
        colors: [Color(0xFFCBD4CC), Color(0x00E4E6DF)],
      ),
    );

ButtonStyle primaryButtonStyle() => ElevatedButton.styleFrom(
      foregroundColor: const Color(0xFFF7F3E6),
      backgroundColor: JColors.primaryBottom,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      minimumSize: const Size(76, 42),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      textStyle: JTextStyles.button,
      shadowColor: const Color(0x20203B2C),
    );

ButtonStyle secondaryButtonStyle() => ElevatedButton.styleFrom(
      foregroundColor: const Color(0xFF294638),
      backgroundColor: JColors.secondaryTop,
      elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
      minimumSize: const Size(112, 44),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: const BorderSide(color: Color(0xFFC4D0C4)),
      ),
      textStyle: JTextStyles.button,
    );
