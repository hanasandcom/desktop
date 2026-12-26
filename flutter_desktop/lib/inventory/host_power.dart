typedef HostRead = Future<Object?> Function(String path);
typedef HostWrite = Future<Object?> Function(
    String path, Map<String, dynamic> body);

const hostNames = {'inspur': 'Inspur', 'ovh': 'OVH'};
const hostActions = {'reboot', 'poweroff'};
const impactFields = [
  'runningVmCount',
  'runningServiceCount',
  'unverifiedVmCount'
];

class HostImpact {
  HostImpact._(this.id, this.name, this.counts, this.online);
  final String id, name;
  final Map<String, int> counts;
  final bool online;
  bool get verified => online && counts['unverifiedVmCount'] == 0;
  bool get active =>
      counts['runningVmCount']! > 0 || counts['runningServiceCount']! > 0;

  static Future<HostImpact> read(String id, HostRead get) async {
    if (!hostNames.containsKey(id)) throw const FormatException();
    final data = await get('host-overview/$id');
    if (data is! Map ||
        data['host'] != id ||
        data['displayName'] is! String ||
        (data['displayName'] as String).trim().isEmpty)
      throw const FormatException();
    final counts = <String, int>{};
    for (final key in impactFields) {
      final value = data[key];
      if (value is! int || value < 0) throw const FormatException();
      counts[key] = value;
    }
    return HostImpact._(id, data['displayName'], Map.unmodifiable(counts),
        data['hostStatus'] == 'online');
  }

  Future<void> request(String action, HostWrite write,
      {required bool confirmed}) async {
    if (!verified || !hostActions.contains(action) || (active && !confirmed))
      throw StateError('Unconfirmed action');
    final response = await write('host-overview/$id/power', {
      'action': action,
      if (active) 'confirmedImpact': true,
      if (active) 'confirmation': name,
      ...counts
    });
    if (response is! Map ||
        response['status'] != 'requested' ||
        response['host'] != id ||
        response['action'] != action ||
        response['requestedAt'] is! String ||
        DateTime.tryParse(response['requestedAt']) == null)
      throw const FormatException();
  }
}
