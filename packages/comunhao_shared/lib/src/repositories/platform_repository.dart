import 'package:supabase_flutter/supabase_flutter.dart';

class PlatformAnnouncement {
  const PlatformAnnouncement({
    required this.title,
    required this.body,
    required this.createdAt,
  });
  final String title;
  final String body;
  final DateTime createdAt;

  factory PlatformAnnouncement.fromMap(Map<String, dynamic> map) =>
      PlatformAnnouncement(
        title: (map['title'] as String? ?? 'Comunicado da Comunhão').trim(),
        body: (map['body'] as String? ?? '').trim(),
        createdAt:
            DateTime.tryParse(map['created_at'] as String? ?? '') ??
            DateTime.now(),
      );
}

class PlatformRepository {
  PlatformRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;
  final SupabaseClient _client;

  Future<List<PlatformAnnouncement>> fetchAnnouncements({
    int limit = 20,
  }) async {
    final rows = await _client
        .from('platform_announcements')
        .select('title, body, created_at')
        .eq('is_published', true)
        .or('audience.eq.all,audience.eq.member,audience.eq.church')
        .order('created_at', ascending: false)
        .limit(limit);
    return rows
        .map(
          (row) => PlatformAnnouncement.fromMap(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<void> sendSupportMessage({
    required String message,
    required String appCode,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AuthException(
        'Sessao expirada. Entra novamente para contactar a Central.',
      );
    }

    await _client.rpc(
      'submit_comunhao_support_message',
      params: {
        'p_message': message.trim(),
        'p_app_code': appCode,
      },
    );
  }
}
