import 'package:flutter/widgets.dart';

/// 카메라가 결과 화면으로 교체되어도, 목록이 다시 보이는 시점을 알린다.
final swingRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// [swingRouteObserver] 가 관찰하는 루트 내비게이터 기준의 경로.
///
/// 탭 화면은 탭 전용 내비게이터 안에 있어 자기 경로는 루트 관찰자에 보이지 않는다.
/// 상세 화면은 루트에 push 되므로, 탭 셸을 감싼 가장 바깥 경로를 구독해야
/// 상세 화면에서 돌아올 때 didPopNext 를 받는다. 탭이 없으면 자기 경로와 같다.
ModalRoute<dynamic>? outermostRoute(BuildContext context) {
  ModalRoute<dynamic>? route = ModalRoute.of(context);
  NavigatorState? navigator = context.findAncestorStateOfType<NavigatorState>();
  while (navigator != null) {
    final parent = navigator.context.findAncestorStateOfType<NavigatorState>();
    if (parent == null) break;
    route = ModalRoute.of(navigator.context) ?? route;
    navigator = parent;
  }
  return route;
}
