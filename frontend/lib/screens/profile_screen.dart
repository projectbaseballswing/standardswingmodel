import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../api/auth_api.dart';
import '../data/session.dart';
import '../theme/app_theme.dart';
import '../widgets/coaching_consent_card.dart';

/// 프로필 화면.
///
/// 스윙 목록의 우측 상단 아바타, 또는 하단 "프로필" 탭을 누르면 들어온다.
/// 세션에 저장된 아이디로 /api/me 를 호출해 이메일(과 추후 닉네임)을 보여준다.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, this.authApi});

  final AuthApi? authApi;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _authApi = widget.authApi ?? AuthApi();
  final _picker = ImagePicker();

  MyInfo? _info;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.authApi == null) _authApi.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final userId = Session.instance.userId;
    // 세션이 없으면(직접 진입 등) 조회할 수 없다.
    if (userId == null) {
      setState(() => _loading = false);
      return;
    }
    try {
      final info = await _authApi.fetchMyInfo(userId);
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // iOS 설정 앱처럼 회색 배경 위에 흰색 둥근 섹션을 쌓는다.
    return Scaffold(
      backgroundColor: AppColors.groupedBackground,
      appBar: AppBar(
        title: const Text('프로필'),
        backgroundColor: AppColors.groupedBackground,
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator.adaptive())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
                children: [
                  _profileHeader(),
                  const SizedBox(height: 28),
                  _sectionTitle('GPT 코칭'),
                  CoachingConsentCard(api: _authApi),
                  const SizedBox(height: 28),
                  _section([
                    _menuItem(
                      icon: CupertinoIcons.person_fill,
                      iconBackground: const Color(0xFF007AFF),
                      label: '계정 정보',
                      onTap: () {
                        // TODO(next): 계정 정보 상세/수정 화면.
                      },
                    ),
                    _menuItem(
                      icon: CupertinoIcons.chart_bar_alt_fill,
                      iconBackground: const Color(0xFF34C759),
                      label: '스윙 통계',
                      onTap: () {
                        // TODO(next): 스윙 통계 화면.
                      },
                    ),
                    _menuItem(
                      icon: CupertinoIcons.gear_solid,
                      iconBackground: const Color(0xFF8E8E93),
                      label: '설정',
                      onTap: () {
                        // TODO(next): 설정 화면.
                      },
                    ),
                  ]),
                  const SizedBox(height: 28),
                  _section([
                    _menuItem(
                      label: '로그아웃',
                      color: AppColors.error,
                      centered: true,
                      onTap: _logout,
                    ),
                  ]),
                ],
              ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, color: AppColors.hint),
    ),
  );

  // 흰 배경의 둥근 섹션. 행 사이에는 아이콘 오른쪽부터 시작하는 얇은 구분선.
  Widget _section(List<Widget> rows) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: ColoredBox(
      color: Colors.white,
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(left: 58),
                child: Divider(height: 0.5),
              ),
            rows[i],
          ],
        ],
      ),
    ),
  );

  // 아바타 + 닉네임(없으면 아이디) + 이메일.
  Widget _profileHeader() {
    final userId = _info?.id ?? Session.instance.userId;
    // 닉네임은 백엔드가 /api/me 에 추가하면 표시된다. 지금은 아이디로 대체.
    final displayName = _info?.nickname ?? userId ?? '사용자';
    final email = _info?.email ?? (_error ?? '정보를 불러오지 못했습니다.');

    return Column(
      children: [
        _avatar(),
        const SizedBox(height: 12),
        Text(
          displayName,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          email,
          style: const TextStyle(fontSize: 14, color: AppColors.hint),
        ),
      ],
    );
  }

  // 프로필 사진. 탭하면 갤러리에서 사진을 골라 설정한다.
  // 우측 하단에 카메라 배지를 올려 "바꿀 수 있다"는 걸 표시.
  Widget _avatar() {
    final image = Session.instance.profileImage;
    return GestureDetector(
      onTap: _pickProfileImage,
      child: Stack(
        children: [
          CircleAvatar(
            radius: 44,
            backgroundColor: const Color(0xFFC7C7CC),
            backgroundImage: image != null ? MemoryImage(image) : null,
            child: image == null
                ? const Icon(CupertinoIcons.person_fill, size: 44, color: Colors.white)
                : null,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(
                CupertinoIcons.camera_fill,
                size: 16,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 갤러리에서 사진을 골라 프로필 사진으로 설정한다(앱 실행 동안 유지).
  Future<void> _pickProfileImage() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return; // 사용자가 취소.
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    setState(() => Session.instance.profileImage = bytes);
    // TODO(backend): 프로필 사진 업로드 API 가 생기면 여기서 서버에도 올린다.
  }

  Widget _menuItem({
    IconData? icon,
    Color? iconBackground,
    required String label,
    required VoidCallback onTap,
    Color? color,
    bool centered = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: centered
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              if (icon != null) ...[
                Container(
                  width: 29,
                  height: 29,
                  decoration: BoxDecoration(
                    color: iconBackground ?? AppColors.hint,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Icon(icon, size: 18, color: Colors.white),
                ),
                const SizedBox(width: 13),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 17,
                  letterSpacing: -0.4,
                  color: color ?? Colors.black,
                ),
              ),
              if (!centered) ...[
                const Spacer(),
                const Icon(
                  CupertinoIcons.chevron_forward,
                  size: 18,
                  color: Color(0xFFC4C4C7),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // 로그아웃 → 세션 비우고 로그인 화면으로. 뒤로가기로 못 돌아오게 go 사용.
  Future<void> _logout() async {
    final api = AuthApi();
    try {
      await api.logout();
    } on ApiException {
      // A network failure must not retain local access to an account.
    } finally {
      api.dispose();
      Session.instance.clear();
      if (mounted) context.go('/login');
    }
  }
}
