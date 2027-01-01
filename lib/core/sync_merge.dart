/// Pure-Dart merge for library snapshots. Mirrors the tombstone/last-write-wins
/// rules used by Drive sync (and previously by the self-hosted server).
library;

Map<String, dynamic> mergeSyncStates(Map<String, dynamic>? serverState, Map<String, dynamic>? incomingState) {
  final a = serverState ?? const <String, dynamic>{};
  final b = incomingState ?? const <String, dynamic>{};
  final recentClearedAt = _asInt(a['recentClearedAt']) > _asInt(b['recentClearedAt'])
      ? _asInt(a['recentClearedAt'])
      : _asInt(b['recentClearedAt']);

  final liked = _mergeList(a['liked'], b['liked'], 'videoId');
  final playlists = _mergeList(a['playlists'], b['playlists'], 'id');
  var recent = _mergeList(a['recent'], b['recent'], 'videoId');
  if (recentClearedAt > 0) {
    recent = recent.where((r) => _asInt(r['updatedAt']) > recentClearedAt).toList();
  }
  recent = recent.where((r) => r['deleted'] == true || r['track'] is Map).take(240).toList();
  return {
    'liked': liked,
    'playlists': playlists,
    'recent': recent,
    'recentClearedAt': recentClearedAt,
  };
}

int _asInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

List<Map<String, dynamic>> _mergeList(dynamic a, dynamic b, String key) {
  final map = <String, Map<String, dynamic>>{};
  for (final list in [a, b]) {
    if (list is! List) continue;
    for (final raw in list) {
      if (raw is! Map) continue;
      final record = Map<String, dynamic>.from(raw);
      final id = record[key];
      if (id is! String || id.isEmpty) continue;
      record[key] = id;
      record['updatedAt'] = _asInt(record['updatedAt']);
      record['deleted'] = record['deleted'] == true;
      final existing = map[id];
      if (existing == null) {
        map[id] = record;
        continue;
      }
      final existingTs = _asInt(existing['updatedAt']);
      final ts = _asInt(record['updatedAt']);
      if (ts > existingTs || (ts == existingTs && record['deleted'] == true && existing['deleted'] != true)) {
        map[id] = record;
      }
    }
  }
  final entries = map.entries.toList()
    ..sort((x, y) {
      final byTs = _asInt(y.value['updatedAt']).compareTo(_asInt(x.value['updatedAt']));
      if (byTs != 0) return byTs;
      return x.key.compareTo(y.key);
    });
  return entries.map((e) => e.value).toList();
}
