import 'dart:ui' show FontFeature, ImageFilter;

import 'package:material_ui/material_ui.dart';

/// CamLink Design Tokens — 1:1 faithful port of the Leica / Blackmagic inspired
/// dark cinema hardware design system from camlink-prototype.html.
abstract final class CamColors {
  static const Color bg = Color(0xFF07090D); // 曜石黑背景
  static const Color surface1 = Color(0xFF0F1218); // 一级底面
  static const Color surface2 = Color(0xFF141820); // 卡片
  static const Color surface3 = Color(0xFF1D222C); // 控件、次按钮
  static const Color sheet = Color(0xFF12161D); // 抽屉
  static const Color recessed = Color(0xFF0A0D12); // 内凹槽（输入框/URL/分段底）

  static const Color text = Color(0xFFF2F4F7); // 主文字
  static const Color text2 = Color(0xFFA3ABB9); // 次文字
  static const Color text3 = Color(0xFF7E8696); // 弱提示

  static const Color amber = Color(0xFFFFD60A); // 主色、对焦框
  static const Color onAmber = Color(0xFF17140A); // 主色上的文字
  static const Color green = Color(0xFF30D158); // 信号、就绪
  static const Color onGreen = Color(0xFF04240D); // 绿底上的文字
  static const Color red = Color(0xFFFF453A); // 录像、隐私警告
  static const Color redSoftText = Color(0xFFFF7A71);
  static const Color ice = Color(0xFF64D2FF); // 电脑模式
  static const Color line = Color(0x14FFFFFF); // 分隔线 8%
  static const Color edgeStroke = Color(0x13FFFFFF); // 1px 金属高光描边 7.5%
  static const Color edgeHighlight = Color(0x24FFFFFF); // 顶边高光
}

abstract final class CamText {
  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const TextStyle countdown = TextStyle(
    fontSize: 132.0,
    fontWeight: FontWeight.w700,
    height: 1.0,
    color: CamColors.amber,
    fontFamily: 'monospace',
    fontFeatures: tabular,
    shadows: <Shadow>[
      Shadow(color: Color(0x80FFD60A), blurRadius: 34),
      Shadow(color: Color(0x6BFFD60A), blurRadius: 96),
    ],
  );

  static const TextStyle headline = TextStyle(
    fontSize: 24.0,
    fontWeight: FontWeight.w700,
    height: 1.25,
    color: CamColors.text,
    letterSpacing: -0.2,
  );

  static const TextStyle title = TextStyle(
    fontSize: 16.0,
    fontWeight: FontWeight.w600,
    height: 1.4,
    color: CamColors.text,
  );

  static const TextStyle button = TextStyle(
    fontSize: 15.5,
    fontWeight: FontWeight.w600,
    height: 1.2,
  );

  static const TextStyle body = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: CamColors.text,
  );

  static const TextStyle label = TextStyle(
    fontSize: 13.0,
    fontWeight: FontWeight.w500,
    height: 1.35,
    color: CamColors.text,
  );

  static const TextStyle caption = TextStyle(
    fontSize: 12.5,
    fontWeight: FontWeight.w400,
    height: 1.55,
    color: CamColors.text2,
  );

  static const TextStyle micro = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w400,
    height: 1.45,
    color: CamColors.text3,
  );

  static const TextStyle monoLg = TextStyle(
    fontSize: 19.0,
    fontWeight: FontWeight.w600,
    height: 1.3,
    color: CamColors.text,
    fontFamily: 'monospace',
    fontFeatures: tabular,
  );

  static const TextStyle mono = TextStyle(
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    height: 1.4,
    color: CamColors.text2,
    fontFamily: 'monospace',
    fontFeatures: tabular,
  );
}

abstract final class CamRadius {
  static const BorderRadius sm = BorderRadius.all(Radius.circular(12));
  static const BorderRadius md = BorderRadius.all(Radius.circular(14));
  static const BorderRadius lg = BorderRadius.all(Radius.circular(18));
  static const BorderRadius xl = BorderRadius.all(Radius.circular(28));
}

abstract final class CamGlass {
  static const Color cardFill = Color(0xE0141820); // rgba(20,24,32,.88)
  static const Color hudFill = Color(0x9E141820); // rgba(20,24,32,.62)
  static const Color privacyFill = Color(0xED080A0E); // rgba(8,10,14,.93)

  static final ImageFilter hudBlur = ImageFilter.blur(sigmaX: 18, sigmaY: 18);
  static final ImageFilter privacyBlur =
      ImageFilter.blur(sigmaX: 32, sigmaY: 32);

  static const List<BoxShadow> cardShadow = <BoxShadow>[
    BoxShadow(
      color: Color(0x73000000),
      blurRadius: 32,
      offset: Offset(0, 12),
    ),
  ];

  static BoxDecoration cardDecoration({
    Color color = cardFill,
    BorderRadius radius = CamRadius.lg,
    Color borderColor = CamColors.edgeStroke,
    bool elevated = false,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: radius,
      border: Border.all(color: borderColor, width: 1.0),
      boxShadow: elevated ? cardShadow : null,
    );
  }
}

abstract final class CamMotion {
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration page = Duration(milliseconds: 320);
  static const Duration sheet = Duration(milliseconds: 380);
  static const Duration breathe = Duration(milliseconds: 2000);

  static const Curve easeOut = Cubic(0.22, 0.8, 0.24, 1.0);
  static const Curve easeInOut = Cubic(0.6, 0.0, 0.3, 1.0);
  static const Curve easeSpring = Cubic(0.34, 1.45, 0.5, 1.0);
}
