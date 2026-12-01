import 'package:flutter/material.dart';

import '../core/json_diagnostic.dart';
import 'json_studio_scope.dart';

/// Bottom bar: validity, first error (click to jump) and document size.
class JsonStatusBar extends StatelessWidget {
  const JsonStatusBar({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = JsonStudioScope.of(context);
    final c = scope.controller;
    final t = scope.theme;
    final l = scope.labels;

    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final errors = c.diagnostics;
        final ok = errors.isEmpty;
        final color =
            c.isEmpty ? t.mutedText : (ok ? t.stringColor : t.errorColor);
        final first = c.firstError;

        Widget label;
        if (c.isEmpty) {
          label = Text(
            l.emptyDocument,
            style: TextStyle(color: t.mutedText, fontSize: 12),
          );
        } else if (ok) {
          label = Text(
            l.valid,
            style: TextStyle(color: t.mutedText, fontSize: 12),
          );
        } else {
          label = Flexible(
            child: PopupMenuButton<JsonDiagnostic>(
              tooltip: '',
              color: t.surface,
              enabled: errors.length > 1,
              onSelected: c.goToDiagnostic,
              itemBuilder:
                  (_) => [
                    for (final d in errors.take(25))
                      PopupMenuItem<JsonDiagnostic>(
                        value: d,
                        height: 34,
                        child: Text(
                          '${d.location}  ${d.message}',
                          style: TextStyle(color: t.text, fontSize: 12.5),
                        ),
                      ),
                  ],
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap:
                    errors.length > 1 ? null : () => c.goToDiagnostic(first!),
                child: Text(
                  '${first!.message}  ·  ${first.location}'
                  '${errors.length > 1 ? '  (+${errors.length - 1})' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: t.errorColor, fontSize: 12),
                ),
              ),
            ),
          );
        }

        return Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: t.surface,
            border: Border(top: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              label,
              if (ok || c.isEmpty)
                const Spacer()
              else
                const SizedBox(width: 12),
              if (ok || c.isEmpty || MediaQuery.sizeOf(context).width > 520)
                Text(
                  '${c.code.lineCount} ${l.lines} · ${c.text.length} ${l.characters}',
                  style: TextStyle(color: t.mutedText, fontSize: 12),
                ),
            ],
          ),
        );
      },
    );
  }
}
