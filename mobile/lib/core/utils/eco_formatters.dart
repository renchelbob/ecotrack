abstract final class const EcoFormatters._() {
  static const String nbsp = '\u00A0';
  static const String minus = '\u2212';

  static const List<String> _monthsShort = <String>[
    'янв',
    'фев',
    'мар',
    'апр',
    'май',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];

  static String formatInt(int value) {
    final isNeg = value < 0;
    final digits = value.abs().toString();
    final buf = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      final posFromEnd = digits.length - i;
      if (i > 0 && posFromEnd % 3 == 0) {
        buf.write(nbsp);
      }
      buf.write(digits[i]);
    }
    return isNeg ? '$minus$buf' : buf.toString();
  }

  static String formatSignedPoints(int delta) {
    if (delta < 0) {
      return '$minus${formatInt(delta.abs())}';
    }
    return '+${formatInt(delta)}';
  }

  static String formatDecimal(
    num value, {
    int decimals = 1,
    bool trimTrailingZeros = false,
  }) {
    final safe = value.isFinite ? value.toDouble() : 0.0;
    final isNeg = safe < 0;
    final fixed = safe.abs().toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final intPart = int.tryParse(parts.first) ?? 0;
    var formattedInt = formatInt(intPart);
    if (isNeg) {
      formattedInt = '$minus$formattedInt';
    }
    if (decimals <= 0 || parts.length < 2) {
      return formattedInt;
    }
    var fracPart = parts[1];
    if (trimTrailingZeros) {
      fracPart = fracPart.replaceFirst(RegExp(r'0+$'), '');
      if (fracPart.isEmpty) {
        return formattedInt;
      }
    }
    return '$formattedInt,$fracPart';
  }

  static String formatStepsLabel(int steps) {
    final mod10 = steps.abs() % 10;
    final mod100 = steps.abs() % 100;
    final unit = switch ((mod10, mod100)) {
      (_, >= 11 && <= 14) => 'шагов',
      (1, _) => 'шаг',
      (>= 2 && <= 4, _) => 'шага',
      _ => 'шагов',
    };
    return '${formatInt(steps)}$nbsp$unit';
  }

  static String formatCo2Grams(int grams) =>
      '${formatInt(grams)}$nbspг${nbsp}CO₂';

  static String formatCo2GramsShort(int grams) => '${formatInt(grams)}$nbspг';

  static String formatCo2Kg(
    int grams, {
    int decimals = 1,
    bool trimTrailingZeros = true,
  }) =>
      '${formatDecimal(grams / 1000.0, decimals: decimals, trimTrailingZeros: trimTrailingZeros)}$nbspкг';

  static String formatCo2KgWithUnit(
    int grams, {
    int decimals = 1,
    bool trimTrailingZeros = true,
  }) =>
      '${formatCo2Kg(grams, decimals: decimals, trimTrailingZeros: trimTrailingZeros)}${nbsp}CO₂';

  static String formatDistanceMeters(num meters) {
    final safe = meters.isFinite && meters >= 0 ? meters.toDouble() : 0.0;
    if (safe >= 1000.0) {
      return '${formatDecimal(safe / 1000.0)}$nbspкм';
    }
    return '${formatInt(safe.round())}$nbspм';
  }

  static String formatRuDate(String rawIso, {DateTime? now}) {
    final parsed = _parseIsoDate(rawIso);
    if (parsed == null) {
      return rawIso;
    }
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final dateOnly = DateTime(parsed.year, parsed.month, parsed.day);
    if (dateOnly == today) {
      return 'Сегодня';
    }
    if (dateOnly == yesterday) {
      return 'Вчера';
    }
    final base = '${parsed.day} ${_monthsShort[parsed.month - 1]}';
    if (parsed.year != today.year) {
      return '$base ${parsed.year}';
    }
    return base;
  }

  static String formatRuDateShort(String rawIso, {DateTime? now}) {
    final parsed = _parseIsoDate(rawIso);
    if (parsed == null) {
      return rawIso;
    }
    final refYear = (now ?? DateTime.now()).year;
    final base = '${parsed.day} ${_monthsShort[parsed.month - 1]}';
    return parsed.year != refYear ? '$base ${parsed.year}' : base;
  }

  static String formatRuDateRange(
    String startIso,
    String endIso, {
    DateTime? now,
  }) {
    final start = _parseIsoDate(startIso);
    final end = _parseIsoDate(endIso);
    if (start == null || end == null) {
      return '$startIso – $endIso';
    }
    final refYear = (now ?? DateTime.now()).year;
    final includeYears = start.year != refYear || end.year != refYear;
    final startLabel = includeYears
        ? '${start.day} ${_monthsShort[start.month - 1]} ${start.year}'
        : '${start.day} ${_monthsShort[start.month - 1]}';
    final endLabel = includeYears
        ? '${end.day} ${_monthsShort[end.month - 1]} ${end.year}'
        : '${end.day} ${_monthsShort[end.month - 1]}';
    return '$startLabel – $endLabel';
  }

  static String formatRuMonth(String rawIso) {
    final parsed = _parseIsoDate(rawIso);
    if (parsed == null) {
      return rawIso;
    }
    const monthsNom = <String>[
      'Январь',
      'Февраль',
      'Март',
      'Апрель',
      'Май',
      'Июнь',
      'Июль',
      'Август',
      'Сентябрь',
      'Октябрь',
      'Ноябрь',
      'Декабрь',
    ];
    return '${monthsNom[parsed.month - 1]} ${parsed.year}';
  }

  static String formatRuTime(String rawIsoDateTime) {
    final parsed = DateTime.tryParse(rawIsoDateTime.trim())?.toLocal();
    if (parsed == null) {
      return '';
    }
    final h = parsed.hour.toString().padLeft(2, '0');
    final m = parsed.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String formatSlotLabelRu(String rawSlot) => switch (rawSlot) {
    'neck' => 'На шею',
    'head' => 'На голову',
    'eyes' => 'На глаза',
    'aura' => 'Аура',
    'companion' => 'Питомец',
    _ => rawSlot,
  };

  static DateTime? _parseIsoDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    final dateOnlyPart = trimmed.split('T').first;
    final chunks = dateOnlyPart.split('-');
    if (chunks.length == 3) {
      final y = int.tryParse(chunks[0]);
      final m = int.tryParse(chunks[1]);
      final d = int.tryParse(chunks[2]);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1) {
        return DateTime(y, m, d);
      }
    }
    return DateTime.tryParse(trimmed)?.toLocal();
  }
}
