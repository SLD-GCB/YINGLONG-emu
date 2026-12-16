import 'package:flutter/material.dart';

import '../services/engine_input_service.dart';
import '../theme/app_theme.dart';

/// A compact controller diagram that mirrors the live virtual input state.
///
/// The drawing covers the controller families exposed by Eden: Pro Controller,
/// Joy-Con pair/left/right, Handheld and GameCube.
class ControllerPreview extends StatelessWidget {
  const ControllerPreview({
    super.key,
    required this.controllerType,
    this.state,
    this.showSurface = true,
  });

  final int controllerType;
  final InputState? state;
  final bool showSurface;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '控制器实时预览',
      child: AspectRatio(
        aspectRatio: 2,
        child: CustomPaint(
          painter: _ControllerPreviewPainter(
            controllerType: controllerType,
            state: state,
            surface: AppTheme.surface,
            surfaceAlt: AppTheme.surfaceAlt,
            outline: AppTheme.textSecondary,
            text: AppTheme.textPrimary,
            accent: AppTheme.accent,
            showSurface: showSurface,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _ControllerPreviewPainter extends CustomPainter {
  _ControllerPreviewPainter({
    required this.controllerType,
    required this.state,
    required this.surface,
    required this.surfaceAlt,
    required this.outline,
    required this.text,
    required this.accent,
    required this.showSurface,
  });

  static const double _designWidth = 520;
  static const double _designHeight = 260;

  final int controllerType;
  final InputState? state;
  final Color surface;
  final Color surfaceAlt;
  final Color outline;
  final Color text;
  final Color accent;
  final bool showSurface;

  bool _pressed(int index) {
    final current = state;
    return current != null &&
        index >= 0 &&
        index < current.buttons.length &&
        current.buttons[index];
  }

  StickState? _stickValue(int index) {
    final current = state;
    if (current == null || index < 0 || index >= current.sticks.length) {
      return null;
    }
    return current.sticks[index];
  }

  Color get _onAccent =>
      accent.computeLuminance() > 0.55 ? Colors.black : Colors.white;

  Paint _fill(Color color) => Paint()..color = color;

  Paint _stroke(Color color, [double width = 1.4]) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  void _text(
    Canvas canvas,
    String value,
    Offset center, {
    double fontSize = 11,
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          color: color ?? text,
          fontSize: fontSize,
          fontWeight: weight,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  }

  void _icon(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          color: color,
          fontSize: size,
          fontFamily: icon.fontFamily,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  }

  Path _roundedRectPath(Rect rect, double radius) {
    return Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  }

  Path _union(Path a, Path b, [Path? c]) {
    final first = Path.combine(PathOperation.union, a, b);
    return c == null ? first : Path.combine(PathOperation.union, first, c);
  }

  void _body(Canvas canvas, Path path) {
    canvas.drawPath(path, _fill(surfaceAlt));
    canvas.drawPath(
      path,
      _stroke(outline.withValues(alpha: 0.55), 1.5),
    );
  }

  void _shoulder(Canvas canvas, Rect rect, String label, bool active) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));
    canvas.drawRRect(shape, _fill(active ? accent : surface));
    canvas.drawRRect(
      shape,
      _stroke(active ? accent : outline.withValues(alpha: 0.55), 1.2),
    );
    _text(
      canvas,
      label,
      rect.center,
      fontSize: 8.5,
      color: active ? _onAccent : text,
    );
  }

  void _roundedButton(
    Canvas canvas,
    Rect rect,
    bool active, {
    String? label,
    double radius = 4,
    double fontSize = 9,
    IconData? icon,
  }) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(shape, _fill(active ? accent : surface));
    canvas.drawRRect(
      shape,
      _stroke(active ? accent : outline.withValues(alpha: 0.55), 1.1),
    );
    if (label != null) {
      _text(
        canvas,
        label,
        rect.center,
        fontSize: fontSize,
        color: active ? _onAccent : text,
      );
    } else if (icon != null) {
      _icon(
        canvas,
        icon,
        rect.center,
        fontSize * 1.35,
        active ? _onAccent : text,
      );
    }
  }

  void _circleButton(
    Canvas canvas,
    Offset center,
    double radius,
    String label,
    bool active, {
    double fontSize = 11,
  }) {
    canvas.drawCircle(center, radius, _fill(active ? accent : surface));
    canvas.drawCircle(
      center,
      radius,
      _stroke(active ? accent : outline.withValues(alpha: 0.55), 1.2),
    );
    _text(
      canvas,
      label,
      center,
      fontSize: fontSize,
      color: active ? _onAccent : text,
    );
  }

  void _iconButton(
    Canvas canvas,
    IconData icon,
    Offset center,
    double radius,
    bool active,
    double iconSize,
  ) {
    canvas.drawCircle(center, radius, _fill(active ? accent : surface));
    canvas.drawCircle(
      center,
      radius,
      _stroke(active ? accent : outline.withValues(alpha: 0.55), 1.1),
    );
    _icon(
      canvas,
      icon,
      center,
      iconSize,
      active ? _onAccent : text,
    );
  }

  void _dpad(
    Canvas canvas,
    Offset center,
    double arm, {
    required int left,
    required int up,
    required int right,
    required int down,
  }) {
    final thickness = arm * 0.55;
    final length = arm * 1.1;
    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: center.translate(0, -arm * 0.52),
        width: thickness,
        height: length,
      ),
      _pressed(up),
      radius: 3.5,
    );
    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: center.translate(0, arm * 0.52),
        width: thickness,
        height: length,
      ),
      _pressed(down),
      radius: 3.5,
    );
    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: center.translate(-arm * 0.52, 0),
        width: length,
        height: thickness,
      ),
      _pressed(left),
      radius: 3.5,
    );
    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: center.translate(arm * 0.52, 0),
        width: length,
        height: thickness,
      ),
      _pressed(right),
      radius: 3.5,
    );
  }

  void _stick(
    Canvas canvas,
    Offset center,
    double radius, {
    required int stickIndex,
    required int buttonIndex,
  }) {
    final buttonActive = _pressed(buttonIndex);
    canvas.drawCircle(center, radius, _fill(surface));
    canvas.drawCircle(
      center,
      radius,
      _stroke(buttonActive ? accent : outline.withValues(alpha: 0.6), 1.4),
    );
    final stick = _stickValue(stickIndex);
    final sx = (stick?.x ?? 0).clamp(-1.0, 1.0).toDouble();
    final sy = (stick?.y ?? 0).clamp(-1.0, 1.0).toDouble();
    final knobCenter = center.translate(sx * radius * 0.5, -sy * radius * 0.5);
    final moved = sx.abs() > 0.25 || sy.abs() > 0.25;
    final knobColor = moved || buttonActive ? accent : surfaceAlt;
    canvas.drawCircle(knobCenter, radius * 0.45, _fill(knobColor));
    canvas.drawCircle(
      knobCenter,
      radius * 0.45,
      _stroke(
        moved || buttonActive ? accent : outline.withValues(alpha: 0.4),
        1.2,
      ),
    );
  }

  void _faceButtons(Canvas canvas, Offset center, double radius) {
    final buttonRadius = radius * 0.62;
    _circleButton(
      canvas,
      center.translate(0, -radius),
      buttonRadius,
      'Y',
      _pressed(3),
      fontSize: 11,
    );
    _circleButton(
      canvas,
      center.translate(radius, 0),
      buttonRadius,
      'B',
      _pressed(1),
      fontSize: 11,
    );
    _circleButton(
      canvas,
      center.translate(0, radius),
      buttonRadius,
      'A',
      _pressed(0),
      fontSize: 11,
    );
    _circleButton(
      canvas,
      center.translate(-radius, 0),
      buttonRadius,
      'X',
      _pressed(2),
      fontSize: 11,
    );
  }

  void _drawPro(Canvas canvas) {
    final body = _union(
      _roundedRectPath(const Rect.fromLTWH(70, 90, 380, 105), 48),
      _roundedRectPath(const Rect.fromLTWH(45, 145, 135, 95), 55),
      _roundedRectPath(const Rect.fromLTWH(340, 145, 135, 95), 55),
    );
    _body(canvas, body);
    _shoulder(canvas, const Rect.fromLTWH(60, 49, 110, 20), 'ZL', _pressed(8));
    _shoulder(canvas, const Rect.fromLTWH(350, 49, 110, 20), 'ZR', _pressed(9));
    _shoulder(canvas, const Rect.fromLTWH(90, 71, 110, 18), 'L', _pressed(6));
    _shoulder(canvas, const Rect.fromLTWH(320, 71, 110, 18), 'R', _pressed(7));

    _stick(
      canvas,
      const Offset(135, 140),
      30,
      stickIndex: 0,
      buttonIndex: 4,
    );
    _stick(
      canvas,
      const Offset(380, 190),
      30,
      stickIndex: 1,
      buttonIndex: 5,
    );
    _dpad(
      canvas,
      const Offset(80, 195),
      18,
      left: 12,
      up: 13,
      right: 14,
      down: 15,
    );
    _faceButtons(canvas, const Offset(430, 145), 22);

    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: const Offset(245, 118),
        width: 22,
        height: 12,
      ),
      _pressed(10),
      label: '+',
      radius: 6,
      fontSize: 11,
    );
    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: const Offset(275, 118),
        width: 22,
        height: 12,
      ),
      _pressed(11),
      label: '−',
      radius: 6,
      fontSize: 11,
    );
    _iconButton(
      canvas,
      Icons.home,
      const Offset(250, 173),
      10,
      _pressed(18),
      12,
    );
    _iconButton(
      canvas,
      Icons.camera_alt_outlined,
      const Offset(290, 173),
      10,
      _pressed(19),
      11,
    );
  }

  void _drawJoyCon(
    Canvas canvas, {
    required bool showLeft,
    required bool showRight,
    required bool showScreen,
  }) {
    canvas.save();
    if (showLeft && !showRight) {
      canvas.translate(105, 0);
    } else if (!showLeft && showRight) {
      canvas.translate(-105, 0);
    }

    if (showLeft) {
      _body(
        canvas,
        _roundedRectPath(const Rect.fromLTWH(85, 65, 140, 175), 45),
      );
    }
    if (showRight) {
      _body(
        canvas,
        _roundedRectPath(const Rect.fromLTWH(295, 65, 140, 175), 45),
      );
    }
    if (showScreen) {
      final screen = RRect.fromRectAndRadius(
        const Rect.fromLTWH(185, 93, 150, 90),
        const Radius.circular(8),
      );
      canvas.drawRRect(screen, _fill(const Color(0xFF111820)));
      canvas.drawRRect(screen, _stroke(accent.withValues(alpha: 0.65), 1.5));
    }

    if (showLeft) {
      _shoulder(canvas, const Rect.fromLTWH(100, 38, 90, 18), 'ZL', _pressed(8));
      _shoulder(canvas, const Rect.fromLTWH(95, 57, 100, 18), 'L', _pressed(6));
      _stick(
        canvas,
        const Offset(155, 118),
        26,
        stickIndex: 0,
        buttonIndex: 4,
      );
      _dpad(
        canvas,
        const Offset(155, 181),
        14,
        left: 12,
        up: 13,
        right: 14,
        down: 15,
      );
      _roundedButton(
        canvas,
        Rect.fromCenter(
          center: Offset(showScreen ? 170 : 203, 99),
          width: 22,
          height: 12,
        ),
        _pressed(11),
        label: '−',
        radius: 6,
        fontSize: 11,
      );
      if (!showScreen) {
        _roundedButton(
          canvas,
          const Rect.fromLTWH(211, 130, 12, 30),
          _pressed(16),
          label: 'SL',
          radius: 4,
          fontSize: 5.5,
        );
        _roundedButton(
          canvas,
          const Rect.fromLTWH(211, 170, 12, 30),
          _pressed(17),
          label: 'SR',
          radius: 4,
          fontSize: 5.5,
        );
      }
      _iconButton(
        canvas,
        Icons.camera_alt_outlined,
        const Offset(113, 213),
        9,
        _pressed(19),
        10,
      );
    }

    if (showRight) {
      _shoulder(canvas, const Rect.fromLTWH(330, 38, 90, 18), 'ZR', _pressed(9));
      _shoulder(canvas, const Rect.fromLTWH(325, 57, 100, 18), 'R', _pressed(7));
      _faceButtons(canvas, const Offset(365, 110), 16);
      _stick(
        canvas,
        const Offset(365, 180),
        26,
        stickIndex: 1,
        buttonIndex: 5,
      );
      _roundedButton(
        canvas,
        Rect.fromCenter(
          center: Offset(showScreen ? 350 : 315, 99),
          width: 22,
          height: 12,
        ),
        _pressed(10),
        label: '+',
        radius: 6,
        fontSize: 11,
      );
      _iconButton(
        canvas,
        Icons.home,
        const Offset(410, 95),
        9,
        _pressed(18),
        11,
      );
      if (!showScreen) {
        _roundedButton(
          canvas,
          const Rect.fromLTWH(297, 130, 12, 30),
          _pressed(20),
          label: 'SL',
          radius: 4,
          fontSize: 5.5,
        );
        _roundedButton(
          canvas,
          const Rect.fromLTWH(297, 170, 12, 30),
          _pressed(21),
          label: 'SR',
          radius: 4,
          fontSize: 5.5,
        );
      }
    }
    canvas.restore();
  }

  void _drawGameCube(Canvas canvas) {
    final body = _union(
      _roundedRectPath(const Rect.fromLTWH(60, 95, 400, 100), 48),
      _roundedRectPath(const Rect.fromLTWH(35, 148, 135, 97), 55),
      _roundedRectPath(const Rect.fromLTWH(350, 148, 135, 97), 55),
    );
    _body(canvas, body);
    _shoulder(canvas, const Rect.fromLTWH(74, 62, 110, 19), 'L', _pressed(8));
    _shoulder(canvas, const Rect.fromLTWH(336, 62, 110, 19), 'R', _pressed(9));
    _shoulder(canvas, const Rect.fromLTWH(205, 35, 110, 19), 'Z', _pressed(7));

    _stick(
      canvas,
      const Offset(135, 140),
      30,
      stickIndex: 0,
      buttonIndex: 4,
    );
    _dpad(
      canvas,
      const Offset(77, 195),
      18,
      left: 12,
      up: 13,
      right: 14,
      down: 15,
    );
    _stick(
      canvas,
      const Offset(370, 190),
      24,
      stickIndex: 1,
      buttonIndex: 5,
    );
    _circleButton(
      canvas,
      const Offset(430, 150),
      18,
      'A',
      _pressed(0),
      fontSize: 14,
    );
    _circleButton(
      canvas,
      const Offset(395, 190),
      13,
      'B',
      _pressed(1),
      fontSize: 11,
    );
    _circleButton(
      canvas,
      const Offset(465, 188),
      13,
      'X',
      _pressed(2),
      fontSize: 11,
    );
    _circleButton(
      canvas,
      const Offset(405, 108),
      13,
      'Y',
      _pressed(3),
      fontSize: 11,
    );
    _roundedButton(
      canvas,
      Rect.fromCenter(
        center: const Offset(260, 165),
        width: 48,
        height: 16,
      ),
      _pressed(10),
      label: 'Start',
      radius: 8,
      fontSize: 7,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (showSurface) {
      final panel = RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 2, _designWidth - 4, _designHeight - 4),
        const Radius.circular(18),
      );
      canvas.save();
      canvas.scale(size.width / _designWidth, size.height / _designHeight);
      canvas.drawRRect(panel, _fill(surface));
      canvas.restore();
    }
    canvas.save();
    canvas.scale(size.width / _designWidth, size.height / _designHeight);
    switch (controllerType) {
      case 1:
        _drawJoyCon(canvas, showLeft: true, showRight: true, showScreen: false);
        break;
      case 2:
        _drawJoyCon(canvas, showLeft: true, showRight: false, showScreen: false);
        break;
      case 3:
        _drawJoyCon(canvas, showLeft: false, showRight: true, showScreen: false);
        break;
      case 4:
        _drawJoyCon(canvas, showLeft: true, showRight: true, showScreen: true);
        break;
      case 5:
        _drawGameCube(canvas);
        break;
      case 0:
      default:
        _drawPro(canvas);
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ControllerPreviewPainter oldDelegate) {
    return oldDelegate.controllerType != controllerType ||
        oldDelegate.state != state ||
        oldDelegate.surface != surface ||
        oldDelegate.accent != accent ||
        oldDelegate.showSurface != showSurface;
  }
}
