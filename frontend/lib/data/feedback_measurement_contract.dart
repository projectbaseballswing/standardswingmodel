/// Interpretation of stored measurements. Future/unknown versions stay unknown.
String? feedbackMeasurementFamily(String? version) {
  if (const {
    '0.2',
    '0.2-draft',
    '0.2.1',
    '0.2.1-draft',
    '0.2.2',
    '0.2.2-draft',
  }.contains(version)) {
    return 'shoulder-width-v1';
  }
  if (const {'0.2.3', '0.2.3-draft'}.contains(version)) return 'torso-leg-v2';
  return null;
}

String? feedbackNormalizedDefinition(String key, String? version) {
  final family = feedbackMeasurementFamily(version);
  final plain = const {
    'hand_x_from_shoulder': '어깨를 기준으로 손이 앞뒤로 얼마나 가 있는지',
    'hand_y_from_shoulder': '어깨를 기준으로 손이 위아래로 얼마나 있는지',
    'shoulder_x_from_hip': '골반을 기준으로 상체가 앞뒤로 얼마나 가 있는지',
    'shoulder_y_from_hip': '골반을 기준으로 어깨가 위아래로 얼마나 있는지',
    'lead_ankle_x_from_hip': '골반을 기준으로 앞발이 앞뒤로 얼마나 가 있는지',
  }[key];
  if (plain != null) {
    final ankle = key == 'lead_ankle_x_from_hip';
    final limit = ankle
        ? '실제 보폭·스탠스 폭·이동 거리가 아니에요.'
        : '실제 거리(cm)는 아니에요.';
    if (family == null) {
      return '$plain 보여주는 값이에요. 저장된 모델의 측정 기준을 확인할 수 없어 최신 단위는 적용하지 않았어요.'
          '${ankle ? ' $limit' : ''}';
    }
    final scale = family == 'torso-leg-v2' && !ankle ? '몸통 길이' : '어깨너비';
    return '$plain 보여주는 값이에요. 사람마다 키·체형이 달라서 $scale를 기준으로 맞춰 쟀고, $limit';
  }
  if (key == 'lead_ankle_y_from_hip') {
    if (family == 'torso-leg-v2') {
      return '뒷발목 높이를 기준으로 앞발이 얼마나 올라가 있는지 보여줘요. 키·체형 차이를 맞춰 쟀지만, 실제 지면에서 든 높이나 촬영 구도의 영향이 사라진 건 아니에요.';
    }
    if (family == 'shoulder-width-v1') {
      return '골반 중심을 기준으로 앞발이 얼마나 올라가 있는지 어깨너비로 맞춰 쟀어요. 실제로 지면에서 발을 든 높이는 아니에요.';
    }
    return '저장된 모델에서 앞발 높이의 기준을 확인할 수 없어 최신 기준은 적용하지 않았어요.';
  }
  return null;
}

String feedbackReportVersion(Map<String, dynamic> report) {
  final overall = report['overall'];
  final supplied = [
    report['model_version'],
    if (overall is Map) overall['model_version'],
  ].where((v) => v != null).toList();
  if (supplied.isEmpty ||
      supplied.any((v) => v is! String || v.isEmpty) ||
      supplied.toSet().length != 1) {
    return 'unknown';
  }
  return supplied.first as String;
}
