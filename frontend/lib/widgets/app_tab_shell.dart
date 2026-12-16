import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_theme.dart';

/// 하단 탭(기록 / 추이 / 프로필)을 가진 앱의 최상위 화면.
///
/// iOS 탭 바처럼 각 탭은 자기 화면 상태(스크롤, 선택한 달 등)를 유지한다.
/// 촬영은 탭이 아니라 기록 화면의 + 버튼에서 모달로 연다.
/// 분석 결과 같은 상세 화면은 루트 내비게이터에 push 되어 탭 바를 가린다.
class AppTabShell extends StatelessWidget {
  const AppTabShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const tabs = <({String label, IconData icon, IconData activeIcon})>[
    (label: '기록', icon: CupertinoIcons.calendar, activeIcon: CupertinoIcons.calendar),
    (label: '추이', icon: CupertinoIcons.chart_bar, activeIcon: CupertinoIcons.chart_bar_fill),
    (label: '프로필', icon: CupertinoIcons.person_crop_circle, activeIcon: CupertinoIcons.person_crop_circle_fill),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: shell,
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: shell.currentIndex,
        activeColor: AppColors.primary,
        inactiveColor: AppColors.tabInactive,
        backgroundColor: const Color(0xF0F9F9F9),
        height: 52,
        onTap: (index) => shell.goBranch(
          index,
          // 이미 선택된 탭을 다시 누르면 그 탭의 첫 화면으로 돌아간다(iOS 동작).
          initialLocation: index == shell.currentIndex,
        ),
        items: [
          for (final tab in tabs)
            BottomNavigationBarItem(
              icon: Icon(tab.icon),
              activeIcon: Icon(tab.activeIcon),
              label: tab.label,
            ),
        ],
      ),
    );
  }
}
