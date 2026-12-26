part of 'control.dart';

// Store only normalized public check results. Never persist a pasted command,
// filesystem path, raw server response or exception text.
enum _Outcome { operational, degraded, down, unknown, unavailable }

_Outcome _outcome(String? value) => switch (value) {
      'up' || 'normal' => _Outcome.operational,
      'outage' || 'down' => _Outcome.down,
      'degraded' || 'investigating' => _Outcome.degraded,
      _ => _Outcome.unknown
    };

class _ControlRun {
  const _ControlRun(this.at, this.outcome, this.verified, this.copy);
  final DateTime at;
  final _Outcome outcome;
  final DateTime? verified;
  final bool copy;
  String encode() => jsonEncode([
        at.toUtc().toIso8601String(),
        outcome.name,
        verified?.toUtc().toIso8601String(),
        copy
      ]);
  static Iterable<_ControlRun> restore(List<String>? values) sync* {
    for (final raw in (values ?? const <String>[]).take(24)) {
      try {
        if (raw.length > 180) continue;
        final v = jsonDecode(raw);
        if (v is! List || v.length != 4) continue;
        yield _ControlRun(
            DateTime.parse(v[0]).toLocal(),
            _Outcome.values.byName(v[1]),
            v[2] == null ? null : DateTime.parse(v[2]).toUtc(),
            v[3]);
      } catch (_) {
        continue;
      }
    }
  }
}

extension _RunPanel on _ControlState {
  String outcome(_Outcome result) => switch (result) {
        _Outcome.operational => tr('Operational', 'I drift', 'Operativo'),
        _Outcome.down => tr('Down', 'Nede', 'Caído'),
        _Outcome.degraded => tr('Degraded', 'Redusert', 'Degradado'),
        _Outcome.unknown => tr('Unknown', 'Ukjent', 'Desconocido'),
        _Outcome.unavailable => tr('Service status unavailable',
            'Tjenestestatus utilgjengelig', 'Estado no disponible')
      };

  String summary(_ControlRun run) => [
        outcome(run.outcome),
        if (run.verified != null) run.verified!.toIso8601String()
      ].join(' · ');

  Widget history(DesktopTheme theme) {
    Widget button(String text, Color color, VoidCallback? action) => TextButton(
        onPressed: action,
        child: Text(text,
            style: TextStyle(
                color: action == null ? theme.textTertiary : color,
                fontSize: 11,
                fontWeight: FontWeight.w700)));
    Widget row(_ControlRun run) {
      final local = run.verified?.toLocal();
      final stamp = local == null
          ? ''
          : ' · ${MaterialLocalizations.of(context).formatShortDate(local)} ${TimeOfDay.fromDateTime(local).format(context)}';
      final error =
          run.outcome == _Outcome.unavailable || run.outcome == _Outcome.down;
      return Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(10),
          decoration: ShapeDecoration(
              color: theme.cardRaised,
              shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(12))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: error
                        ? theme.danger.withValues(alpha: .12)
                        : theme.accentSoft),
                child: DesktopIcon(
                    error ? Icons.warning_amber_outlined : Icons.terminal,
                    style: SymbolStyle.run,
                    size: 18,
                    color: error ? theme.danger : theme.accent)),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Row(children: [
                    Expanded(
                        child: Text(
                            run.copy
                                ? tr(
                                    'Diagnostics copied',
                                    'Diagnostikk kopiert',
                                    'Diagnóstico copiado')
                                : tr('Health check', 'Helsesjekk',
                                    'Comprobación'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: theme.text))),
                    Text(TimeOfDay.fromDateTime(run.at).format(context),
                        style: TextStyle(
                            color: theme.textTertiary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600))
                  ]),
                  const SizedBox(height: 4),
                  SelectableText(
                      run.outcome == _Outcome.unavailable
                          ? tr('Check failed', 'Sjekken mislyktes',
                              'Error de comprobación')
                          : '${outcome(run.outcome)}$stamp',
                      maxLines: 2,
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: theme.textSecondary)),
                  Wrap(spacing: 12, children: [
                    if (!run.copy)
                      button(tr('Run again', 'Kjør igjen', 'Volver a ejecutar'),
                          theme.accent, busy ? null : check),
                    button(tr('Copy', 'Kopier', 'Copiar'), theme.textSecondary,
                        () => copyRun(run))
                  ])
                ]))
          ]));
    }

    return Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(top: 12),
        decoration: ShapeDecoration(
            color: theme.card,
            shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: theme.divider))),
        child: Column(children: [
          Row(children: [
            Expanded(
                child: Text(tr('Run history', 'Kjørehistorikk', 'Historial'),
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: theme.text))),
            button(
                tr('Clear', 'Tøm', 'Borrar'), theme.danger, () => record(null))
          ]),
          for (final run in runs.take(8)) row(run)
        ]));
  }
}
