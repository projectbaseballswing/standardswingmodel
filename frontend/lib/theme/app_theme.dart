import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 앱 전체에서 쓰는 색상과 테마.
///
/// 디자인 방향: iOS(Human Interface Guidelines) 스타일.
/// - iOS 시스템 회색 계열(그룹 배경 #F2F2F7, 구분선 #C6C6C8, 보조 글자 #8A8A8E)
/// - 물결(ripple) 효과 없음, iOS 화면 전환·스크롤 튕김, 흰 배경의 대화상자/카드
class AppColors {
  static const Color primary = Color(0xFFFF4A4A); // 피그마 Red-400
  static const Color fieldFill = Color(0xFFF2F2F7); // 입력창 배경 (iOS systemGray6)
  static const Color hint = Color(0xFF8A8A8E); // placeholder / 보조 글자 (iOS secondaryLabel)
  static const Color subtitle = Color(0xFF3C3C43); // 부제 글자색
  static const Color link = Color(0xFF8A8A8E); // 하단 링크 글자색
  static const Color error = Color(0xFFFF3B30); // 오류 (iOS systemRed)
  static const Color success = Color(0xFF8A8A8E); // "사용할 수 있는 이메일입니다." 안내
  static const Color gray600 = Color(0xFF3C3C43); // 달력 요일/날짜 글자색
  static const Color line = Color(0xFFE5E5EA); // 달력 구분선 (iOS systemGray5)

  /// iOS 그룹 목록 배경 (systemGroupedBackground).
  static const Color groupedBackground = Color(0xFFF2F2F7);

  /// iOS 구분선 (opaqueSeparator).
  static const Color separator = Color(0xFFC6C6C8);

  /// 탭 바 비선택 아이콘 (iOS systemGray).
  static const Color tabInactive = Color(0xFF999999);
}

const String appFontFamily = 'Pretendard';

ThemeData buildAppTheme() {
  const scheme = ColorScheme.light(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    secondary: AppColors.primary,
    onSecondary: Colors.white,
    error: AppColors.error,
    surface: Colors.white,
    onSurface: Colors.black,
    onSurfaceVariant: AppColors.hint,
    // Material 3 가 표면에 섞는 분홍빛(primary 틴트)을 없애고 iOS 회색으로 맞춘다.
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: Colors.white,
    surfaceContainerHighest: AppColors.fieldFill,
    primaryContainer: Color(0xFFFFE5E5),
    onPrimaryContainer: AppColors.primary,
    secondaryContainer: AppColors.fieldFill,
    onSecondaryContainer: Colors.black,
    outline: AppColors.separator,
    outlineVariant: AppColors.line,
  );

  final rounded12 = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(12),
  );
  const buttonText = TextStyle(
    fontFamily: appFontFamily,
    fontSize: 17,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.4,
  );

  return ThemeData(
    useMaterial3: true,
    // iOS 동작: 화면 전환(밀어서 뒤로가기), 스크롤 튕김, 텍스트 선택 핸들, adaptive 위젯.
    platform: TargetPlatform.iOS,
    fontFamily: appFontFamily,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    canvasColor: Colors.white,
    dividerColor: AppColors.separator,
    // 안드로이드 특유의 물결 효과 대신 iOS 처럼 효과 없이 반응한다.
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.black.withValues(alpha: 0.04),
    hoverColor: Colors.black.withValues(alpha: 0.03),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
      },
    ),
    cupertinoOverrideTheme: const CupertinoThemeData(
      primaryColor: AppColors.primary,
      textTheme: CupertinoTextThemeData(
        textStyle: TextStyle(
          fontFamily: appFontFamily,
          fontSize: 17,
          color: Colors.black,
          letterSpacing: -0.4,
        ),
      ),
    ),
    // 자동 뒤로가기 버튼도 iOS 모양(‹)으로. 웹에서는 기본이 ← 로 나온다.
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) =>
          const Icon(Icons.arrow_back_ios_new, size: 20),
    ),
    // iOS 내비게이션 바: 흰 배경, 17pt 굵은 제목, 하단 얇은 구분선.
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      toolbarHeight: 48,
      foregroundColor: Colors.black,
      iconTheme: IconThemeData(color: AppColors.primary),
      actionsIconTheme: IconThemeData(color: AppColors.primary),
      shape: Border(
        bottom: BorderSide(color: AppColors.separator, width: 0.5),
      ),
      titleTextStyle: TextStyle(
        fontFamily: appFontFamily,
        color: Colors.black,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: rounded12,
        textStyle: buttonText,
        elevation: 0,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: rounded12,
        textStyle: buttonText,
        elevation: 0,
        shadowColor: Colors.transparent,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: rounded12,
        textStyle: buttonText,
        side: const BorderSide(color: AppColors.separator),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: buttonText.copyWith(fontWeight: FontWeight.w400),
        overlayColor: Colors.transparent,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(overlayColor: Colors.transparent),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.fieldFill,
      hintStyle: const TextStyle(color: AppColors.hint),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: rounded12,
    ),
    // iOS 경고창 느낌: 흰 배경, 큰 라운드, 그림자 최소.
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      titleTextStyle: const TextStyle(
        fontFamily: appFontFamily,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: Colors.black,
      ),
      contentTextStyle: const TextStyle(
        fontFamily: appFontFamily,
        fontSize: 14,
        height: 1.45,
        color: AppColors.subtitle,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(14)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    // iOS 에는 스낵바가 없다. 떠 있는 둥근 토스트로 보이게 한다.
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xEE1C1C1E),
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentTextStyle: const TextStyle(
        fontFamily: appFontFamily,
        fontSize: 15,
        color: Colors.white,
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.separator,
      thickness: 0.5,
      space: 0.5,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: AppColors.primary,
      titleTextStyle: TextStyle(
        fontFamily: appFontFamily,
        fontSize: 17,
        color: Colors.black,
        letterSpacing: -0.4,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.fieldFill,
      selectedColor: AppColors.primary,
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      showCheckmark: false,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.hint,
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: AppColors.primary,
      thumbColor: Colors.white,
      inactiveTrackColor: AppColors.line,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      side: const BorderSide(color: AppColors.separator, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.primary
            : Colors.transparent,
      ),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: Colors.white,
      elevation: 0,
      selectedItemColor: AppColors.primary,
      unselectedItemColor: AppColors.tabInactive,
    ),
  );
}
