/// Deliberately small offline grammar. Ambiguous or past dates stay unscheduled.
class QuickReminderParser {
  static final _unclear = RegExp(
    r'大概|大约|可能|也许|左右|差不多|待定|暂定|不确定|看情况|如果|假如|有空|稍后|尽快|或者|还是|分别|然后|等.+再|[?？]|是否|不(?:要|用).{0,8}提醒|取消提醒|\b(?:do not|don.t|never) remind\b|\b(maybe|perhaps|around|approximately|unless|if|either|or|sometime)\b|たぶん|多分|未定|ごろ',
    caseSensitive: false,
  );
  static final _recurrenceIntent = RegExp(
    r'每天|每日|毎日|每周|毎週|每星期|每月|每年|工作日|平日|\b(?:daily|weekly|monthly|yearly|weekdays)\b|every\s+',
    caseSensitive: false,
  );
  static final _advanceMarker = RegExp(
    r'提前|之前|before|in advance',
    caseSensitive: false,
  );
  static final _boundedRecurrence = RegExp(
    r'[;；。\n]|[0-9一二两三四五六七八九十]+\s*(?:天|周|星期|个月|月|年)|截至|截止|直到|到期|until|ending',
    caseSensitive: false,
  );
  static final _clockToken = RegExp(
    r'(?:\d{1,2}|[一二两三四五六七八九十]{1,3})(?::\d{2}|[点時]|\s*(?:am|pm)\b)',
    caseSensitive: false,
  );
  static final _dailyPattern = RegExp(
    r'每天|每日|毎日|\bdaily\b|every day',
    caseSensitive: false,
  );
  static final _workdayPattern = RegExp(
    r'工作日|平日|\bweekdays\b|every workday',
    caseSensitive: false,
  );
  static final _weeklyPattern = RegExp(
    r'(?:每周|每星期|毎週)[一二三四五六日天月火水木金土]|every (?:mon|tues|wednes|thurs|fri|satur|sun)day',
    caseSensitive: false,
  );
  static final _multiWeeklyPattern = RegExp(
    r'(?:每周|每星期|毎週)[一二三四五六日天月火水木金土][、和及至到-]',
  );
  static final _weekdayRangePattern = RegExp(
    r'(?:周|星期)[一二三四五六日天]\s*(?:到|至|-|~|～|[、和及与])\s*(?:周|星期)?[一二三四五六日天]|(?:周六|星期六)\s*(?:周日|周天|星期日|星期天)|\b(?:mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)(?:day)?\s*(?:to|through|-|~)\s*(?:mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun)(?:day)?\b',
    caseSensitive: false,
  );
  static final _wordCharBeforeBareNumber = RegExp(
    r'[\p{L}\p{N}_]$',
    unicode: true,
  );
  static const int maxParseLength = 500;
  static final _cjkNumber = RegExp(
    r'(?<![零〇一二两三四五六七八九十])([零〇一二两三四五六七八九十]{1,3})(?=分钟|小时|点|分|時|時間)',
  );
  static final _spokenClockMinute = RegExp(
    r'([点時])([零〇一二两三四五六七八九十]{1,3})(?![零〇一二两三四五六七八九十]|\s*[分点時])',
  );
  static final _clockQuarter = RegExp(r'([点時])(一刻|三刻)');
  static final _halfHourRelative = RegExp(
    r'(?<!\d)(?:(\d+|[一二两])\s*个?半|半\s*个?)(?:小时|小時|時間)(后|後)',
  );
  static final _cjkZeroDigit = RegExp(r'[零〇](?=\d)');
  static final _compoundRelativeDuration = RegExp(
    r'(?<![\d:.：])(\d+)\s*(?:小时|小時|時間|hours?|hrs?)\s*(?:零|〇)?\s*(\d+)\s*(?:分钟|minutes?|mins?|分)(?:后|後|\s+later)?(?![a-z])',
    caseSensitive: false,
  );
  static final _relativeDuration = RegExp(
    r'(?<![\d:.：])(\d+)\s*(分钟|小時|小时|minutes?|mins?|hours?|hrs?|分|時間)(?:后|後|\s+later)?(?![a-z])',
    caseSensitive: false,
  );
  static final _relativeClockPrefix = RegExp(r'\d\s*[:：.点時]\s*$');
  static final _hoursUnit = RegExp(r'小时|小時|時間|hour|hr', caseSensitive: false);
  static final _dayMarker = RegExp(
    r'今天|明天|大后天|后天|今晚|明晚|明早|今早|明日|今日|today|tomorrow',
    caseSensitive: false,
  );
  static final _relativeDaysPattern = RegExp(
    r'(?:(?<![\d])(\d{1,3}|[一二两三四五六七八九十]{1,3})\s*天(?:后|後)|\bin\s+(\d{1,3})\s+days?\b|\b(\d{1,3})\s+days?\s+later\b)',
    caseSensitive: false,
  );
  static final _periodOnlyMarker = RegExp(r'上午|早上|早晨|下午|晚上|中午|午前|午後');
  static final _standaloneAmPmMarker = RegExp(
    r'\b\d{1,2}(?::\d{2})?\s*(?:am|pm)\b',
    caseSensitive: false,
  );
  static final _timePattern = RegExp(
    r'(?<![\d:：.])(上午|早上|早晨|下午|晚上|中午|午前|午後|\b(?:am|pm)\b)?\s*(\d+)(?:\s*[:：]\s*(\d*)|\s*([点時])(?!間)(?:\s*(半|[零〇]?\d+分?))?)?(?:\s*(am|pm)\b)?',
    caseSensitive: false,
  );
  static final _invalidClockTail = RegExp(
    r'^[\d:]|^[.：]\d|^\s*[:：]\s*\d|^(?:am|pm)[a-z]',
    caseSensitive: false,
  );
  static final _invalidColonClockUnit = RegExp(
    r'^\s*(?:分钟|分[后後]|秒|(?:minutes?|mins?|seconds?)\b)',
    caseSensitive: false,
  );
  static final _invalidSpokenTail = RegExp(r'^\s*[零〇一二两三四五六七八九十半点時]');
  static final _bareHourTail = RegExp(r'^(?:\s|[,，、。;；]|$)');
  static final _durationUnit = RegExp(
    r'^\s*(?:分钟|小时|小時|時間|分|秒|(?:minutes?|mins?|hours?|hrs?|seconds?)\b)',
    caseSensitive: false,
  );
  static final _pastMarker = RegExp(
    r'昨天|前天|昨日|一昨日|上周|上星期|先週|\byesterday\b|last week',
    caseSensitive: false,
  );
  static final _explicitDate = RegExp(r'(?<!\d)(\d{4,})[-年](\d+)[-月](\d+)日?');
  static final _timezoneSuffix = RegExp(
    r'\b(?:UTC|GMT)\b|\d[Zz]\b|[+-]\d{2}:?\d{2}',
    caseSensitive: false,
  );
  static final _leadingIsoT = RegExp(r'^[Tt]');
  static final _cjkWeekday = RegExp(r'(?:每周|毎週|每星期|星期|周)([一二三四五六日天月火水木金土])');
  static final _englishWeekday = RegExp(
    r'\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b',
    caseSensitive: false,
  );
  static const _englishWeekdayMap = {
    'monday': 1,
    'tuesday': 2,
    'wednesday': 3,
    'thursday': 4,
    'friday': 5,
    'saturday': 6,
    'sunday': 7,
  };
  static final _nextWeekPattern = RegExp(
    r'下周|下星期|来週|next week|\bnext\s+(?:mon|tues|wednes|thurs|fri|satur|sun)day',
    caseSensitive: false,
  );
  static final _thisWeekPattern = RegExp(
    r'本周|这周|今週|this week',
    caseSensitive: false,
  );

  static bool isAmbiguous(String text) => _unclear.hasMatch(text);
  static bool hasRecurrenceIntent(String text) =>
      _recurrenceIntent.hasMatch(text);

  /// Only one unbounded cadence and one readable clock may bypass AI review.
  static String? recurrence(String text) {
    if (text.length > maxParseLength ||
        _advanceMarker.hasMatch(text) ||
        isAmbiguous(text) ||
        _timezoneSuffix.hasMatch(text) ||
        _boundedRecurrence.hasMatch(text)) {
      return null;
    }
    final clocks = _clockToken.allMatches(text).length;
    if (clocks != 1 ||
        _readClock(_normalizeCjkNumbers(text), requireMarker: true) == null) {
      return null;
    }
    final matches = <String>[];
    if (_dailyPattern.hasMatch(text)) {
      matches.add('daily');
    }
    if (_workdayPattern.hasMatch(text)) {
      matches.add('workday');
    }
    if (_weeklyPattern.allMatches(text).length == 1) {
      matches.add('weekly');
    }
    if (_multiWeeklyPattern.hasMatch(text)) {
      return null;
    }
    return matches.length == 1 ? matches.single : null;
  }

  static DateTime? parse(String text, {DateTime? now}) {
    if (text.length > maxParseLength || isAmbiguous(text)) return null;
    text = _normalizeCjkNumbers(text);
    if (_timezoneSuffix.hasMatch(text)) return null;
    final local = (now ?? DateTime.now()).toLocal();
    return _parse(text, local);
  }

  static String _normalizeCjkNumbers(String text) {
    const digits = {
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    String parseNumeral(String value) {
      if (!value.contains('十')) {
        if (value.length == 2 &&
            (value.startsWith('零') || value.startsWith('〇'))) {
          final ones = digits[value[1]];
          if (ones != null) return '0$ones';
        }
        return '${digits[value] ?? value}';
      }
      final parts = value.split('十');
      if (parts.length != 2) return value;
      return '${(parts.first.isEmpty ? 1 : digits[parts.first] ?? 0) * 10 + (parts.last.isEmpty ? 0 : digits[parts.last] ?? 0)}';
    }

    var normalized = text.replaceAllMapped(_halfHourRelative, (match) {
      final wholeRaw = match.group(1);
      final suffix = match.group(2)!;
      if (wholeRaw == null) return '30分钟$suffix';
      if (wholeRaw.length > 2) return match.group(0)!;
      final whole = int.tryParse(wholeRaw) ?? digits[wholeRaw] ?? 1;
      return '${whole * 60 + 30}分钟$suffix';
    });
    normalized = normalized.replaceAllMapped(_clockQuarter, (match) {
      final sep = match.group(1)!;
      return '$sep${match.group(2) == '一刻' ? '15分' : '45分'}';
    });
    normalized = normalized.replaceAllMapped(
      _cjkNumber,
      (match) => parseNumeral(match.group(1)!),
    );
    normalized = normalized.replaceAllMapped(_spokenClockMinute, (match) {
      final sep = match.group(1)!;
      final parsed = parseNumeral(match.group(2)!);
      final numVal = int.tryParse(parsed);
      if (numVal != null && numVal >= 1 && numVal <= 59) {
        return '$sep$parsed分';
      }
      return match.group(0)!;
    });
    return normalized.replaceAll(_cjkZeroDigit, '0');
  }

  static DateTime? _parse(String text, DateTime local) {
    for (final compound in _compoundRelativeDuration.allMatches(text)) {
      final prefix = text.substring(0, compound.start).toLowerCase();
      final matched = compound.group(0)!.toLowerCase();
      if (prefix.endsWith('in ') ||
          matched.endsWith('后') ||
          matched.endsWith('後') ||
          matched.endsWith('later')) {
        if (_relativeClockPrefix.hasMatch(prefix)) return null;
        final hoursText = compound.group(1)!;
        final minutesText = compound.group(2)!;
        if (hoursText.length > 3 || minutesText.length > 3) return null;
        final hours = int.parse(hoursText);
        final mins = int.parse(minutesText);
        final totalMinutes = hours * 60 + mins;
        if (totalMinutes > 0) {
          return local.add(Duration(minutes: totalMinutes));
        }
      }
    }
    for (final relative in _relativeDuration.allMatches(text)) {
      // A number of minutes without a relative marker is a duration, not a date.
      final prefix = text.substring(0, relative.start).toLowerCase();
      final matched = relative.group(0)!.toLowerCase();
      if (prefix.endsWith('in ') ||
          matched.endsWith('后') ||
          matched.endsWith('後') ||
          matched.endsWith('later')) {
        if (_relativeClockPrefix.hasMatch(prefix)) return null;
        final amountText = relative.group(1)!;
        if (amountText.length > 4) return null;
        final amount = int.parse(amountText);
        if (amount == 0) return null;
        final hours = _hoursUnit.hasMatch(relative.group(2)!);
        return local.add(Duration(minutes: hours ? amount * 60 : amount));
      }
    }
    final exact = _calendar(text, local);
    if (exact.matched) return exact.time;
    final relativeDays = _parseRelativeDays(text, local);
    if (relativeDays != null) return relativeDays;
    final day = _dayMarker.firstMatch(text);
    if (day == null &&
        !_periodOnlyMarker.hasMatch(text) &&
        !_standaloneAmPmMarker.hasMatch(text)) {
      return null;
    }
    final marker = day?.group(0)?.toLowerCase() ?? '今天';
    final offset = ['明天', '明早', '明晚', '明日', 'tomorrow'].contains(marker)
        ? 1
        : marker == '大后天'
        ? 3
        : marker == '后天'
        ? 2
        : 0;
    final clock = _readClock(
      text.substring(day?.end ?? 0),
      eveningMarker: marker == '今晚' || marker == '明晚',
      requireMarker: day == null,
    );
    if (clock == null) return null;
    final date = DateTime.utc(local.year, local.month, local.day + offset);
    return _futureWallClock(date, clock, local);
  }

  static ({int hour, int minute})? _readClock(
    String text, {
    bool eveningMarker = false,
    bool requireMarker = false,
  }) {
    for (final time in _timePattern.allMatches(text)) {
      final hourText = time.group(2)!;
      final colonMinutes = time.group(3);
      final spokenHourMarker = time.group(4);
      final spokenMinutes = time.group(5);
      final periodBefore = time.group(1)?.toLowerCase();
      final periodAfter = time.group(6)?.toLowerCase();
      final tail = text.substring(time.end);
      final minuteDigits = spokenMinutes == null || spokenMinutes == '半'
          ? null
          : spokenMinutes.replaceAll(RegExp(r'[分零〇]'), '');
      if (hourText.length > 2 ||
          (colonMinutes != null &&
              (colonMinutes.length != 2 ||
                  _invalidColonClockUnit.hasMatch(tail))) ||
          (minuteDigits != null && minuteDigits.length > 2) ||
          _invalidClockTail.hasMatch(tail) ||
          (spokenHourMarker != null && _invalidSpokenTail.hasMatch(tail)) ||
          (periodBefore != null && periodAfter != null)) {
        continue;
      }
      final period = periodBefore ?? periodAfter ?? '';
      if (colonMinutes == null &&
          spokenHourMarker == null &&
          period.isEmpty) {
        if (requireMarker ||
            !_bareHourTail.hasMatch(tail) ||
            _durationUnit.hasMatch(tail)) {
          continue;
        }
        // Reject bare numbers directly attached to subject/item nouns such as
        // "税法1", "阶段2", or "CPA2" so they are never mistaken for 01:00 AM.
        if (time.start > 0 &&
            _wordCharBeforeBareNumber.hasMatch(text.substring(0, time.start))) {
          continue;
        }
      }
      var hour = int.parse(hourText);
      final minute = spokenMinutes == '半'
          ? 30
          : int.tryParse(colonMinutes ?? minuteDigits ?? '0');
      if (hour > 23 || minute == null || minute > 59) continue;
      if ((period == 'am' || period == 'pm') && (hour < 1 || hour > 12)) {
        continue;
      }
      final evening =
          ['下午', '晚上', '午後', 'pm'].contains(period) ||
          (period == '中午' && hour >= 1 && hour <= 4) ||
          (period.isEmpty && eveningMarker);
      if (evening && hour < 12) hour += 12;
      if (['am', '上午', '早上', '早晨', '午前'].contains(period) && hour == 12) {
        hour = 0;
      }
      return (hour: hour, minute: minute);
    }
    return null;
  }

  static DateTime? _futureWallClock(
    DateTime date,
    ({int hour, int minute}) clock,
    DateTime now,
  ) {
    final value = DateTime(
      date.year,
      date.month,
      date.day,
      clock.hour,
      clock.minute,
    );
    bool matches(DateTime time) =>
        time.year == date.year &&
        time.month == date.month &&
        time.day == date.day &&
        time.hour == clock.hour &&
        time.minute == clock.minute;
    if (!matches(value) || !value.isAfter(now)) return null;

    // During a fold two instants can share this clock. The text gives no offset.
    final before = value.subtract(const Duration(days: 1)).timeZoneOffset;
    final after = value.add(const Duration(days: 1)).timeZoneOffset;
    final shift = before - after;
    if (shift > Duration.zero) {
      final alternate = value.timeZoneOffset == before
          ? value.add(shift)
          : value.subtract(shift);
      if (matches(alternate)) return null;
    }
    return value;
  }

  static DateTime tonight(DateTime now) {
    final local = now.toLocal();
    final value = DateTime(local.year, local.month, local.day, 20);
    return value.isAfter(local)
        ? value
        : DateTime(local.year, local.month, local.day + 1, 20);
  }

  static ({bool matched, DateTime? time}) _calendar(String text, DateTime now) {
    if (_pastMarker.hasMatch(text) ||
        _multiWeeklyPattern.hasMatch(text) ||
        _weekdayRangePattern.hasMatch(text)) {
      return (matched: true, time: null);
    }
    final date = _explicitDate.firstMatch(text);
    if (date != null) {
      if (date.group(1)!.length != 4 ||
          date.group(2)!.length > 2 ||
          date.group(3)!.length > 2) {
        return (matched: true, time: null);
      }
      final y = int.parse(date.group(1)!),
          m = int.parse(date.group(2)!),
          d = int.parse(date.group(3)!);
      final tail = text.substring(date.end).replaceFirst(_leadingIsoT, '');
      final clock = _readClock(tail);
      final day = DateTime.utc(y, m, d);
      if (clock == null ||
          y < 1900 ||
          y > 2200 ||
          day.month != m ||
          day.day != d) {
        return (matched: true, time: null);
      }
      return (matched: true, time: _futureWallClock(day, clock, now));
    }
    final mark = _cjkWeekday.firstMatch(text)?.group(1);
    int? weekday = const {
      '一': 1,
      '二': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '日': 7,
      '天': 7,
      '月': 1,
      '火': 2,
      '水': 3,
      '木': 4,
      '金': 5,
      '土': 6,
    }[mark];
    // Preserve original last-matching-weekday-index precedence across English names.
    for (final match in _englishWeekday.allMatches(text)) {
      final candidate = _englishWeekdayMap[match.group(1)!.toLowerCase()];
      if (candidate != null && (weekday == null || candidate > weekday)) {
        weekday = candidate;
      }
    }
    final business = _workdayPattern.hasMatch(text);
    final daily = _dailyPattern.hasMatch(text);
    if (weekday == null && !business && !daily) {
      return (matched: false, time: null);
    }
    final clock = _readClock(text);
    if (clock == null) return (matched: true, time: null);
    final next = _nextWeekPattern.hasMatch(text);
    final current = _thisWeekPattern.hasMatch(text);
    if (weekday != null && (next || current)) {
      final date = DateTime.utc(
        now.year,
        now.month,
        now.day - now.weekday + weekday + (next ? 7 : 0),
      );
      return (matched: true, time: _futureWallClock(date, clock, now));
    }
    for (var offset = 0; offset < 8; offset++) {
      final date = DateTime.utc(now.year, now.month, now.day + offset);
      if ((weekday != null && date.weekday != weekday) ||
          (business && date.weekday > 5)) {
        continue;
      }
      if (offset == 0 &&
          clock.hour * 60 + clock.minute <= now.hour * 60 + now.minute) {
        continue;
      }
      return (matched: true, time: _futureWallClock(date, clock, now));
    }
    return (matched: true, time: null);
  }

  static DateTime tomorrowMorning(DateTime now) {
    final local = now.toLocal();
    return DateTime(local.year, local.month, local.day + 1, 9);
  }

  static DateTime nextMondayMorning(DateTime now) {
    final local = now.toLocal();
    final daysUntilMonday = (DateTime.monday - local.weekday + 7) % 7;
    final offset = daysUntilMonday == 0 ? 7 : daysUntilMonday;
    return DateTime(local.year, local.month, local.day + offset, 9);
  }

  static DateTime? _parseRelativeDays(String text, DateTime local) {
    final match = _relativeDaysPattern.firstMatch(text);
    if (match == null) return null;
    final raw = match.group(1) ?? match.group(2) ?? match.group(3);
    if (raw == null || raw.isEmpty) return null;
    final days = _parseSmallCjkOrAsciiInt(raw);
    if (days == null || days < 1 || days > 365) return null;
    final clock =
        _readClock(text.substring(match.end)) ??
        _readClock(text.substring(0, match.start), requireMarker: true);
    if (clock == null) return null;
    final date = DateTime.utc(local.year, local.month, local.day + days);
    return _futureWallClock(date, clock, local);
  }

  static int? _parseSmallCjkOrAsciiInt(String value) {
    final ascii = int.tryParse(value);
    if (ascii != null) return ascii;
    const digits = {
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    if (!value.contains('十')) {
      return value.length == 1 ? digits[value] : null;
    }
    final parts = value.split('十');
    if (parts.length != 2) return null;
    final tens = parts.first.isEmpty ? 1 : digits[parts.first];
    final ones = parts.last.isEmpty ? 0 : digits[parts.last];
    if (tens == null || ones == null) return null;
    return tens * 10 + ones;
  }

  static final _inlineTagPattern = RegExp(
    r'(?:^|[\s\u3000])[#＃]([\p{L}\p{N}_\-]{1,24})',
    unicode: true,
  );
  static final _inlineProjectPattern = RegExp(
    r'(?:^|[\s\u3000])[@＠]([\p{L}\p{N}_\-]{1,24})',
    unicode: true,
  );
  static final _inlinePriorityPattern = RegExp(
    r'(?:^|[\s\u3000])[!！]([1-4])(?=[\s\u3000]|$)',
  );
  static final _digitsOnlyPattern = RegExp(r'^\d+$');

  /// Extracts up to [maxTags] deduplicated inline `#tag` (or full-width `＃tag`)
  /// tokens preceded by start-of-string or whitespace. Skips pure numeric markers
  /// (e.g. `#123`) and URL fragments without touching the original text.
  static List<String> extractTags(String text, {int maxTags = 5}) {
    if (text.isEmpty ||
        (!text.contains('#') && !text.contains('＃')) ||
        maxTags <= 0) {
      return const [];
    }
    final seen = <String>{};
    final tags = <String>[];
    final sample = text.length > maxParseLength
        ? text.substring(0, maxParseLength)
        : text;
    for (final match in _inlineTagPattern.allMatches(sample)) {
      final raw = match.group(1);
      if (raw == null) continue;
      final cleaned = raw.replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
      if (cleaned.isEmpty || _digitsOnlyPattern.hasMatch(cleaned)) continue;
      final lower = cleaned.toLowerCase();
      if (seen.add(lower)) {
        tags.add(cleaned);
        if (tags.length >= maxTags) break;
      }
    }
    return tags;
  }

  /// Extracts the first inline `@project` (or full-width `＠project`) token
  /// preceded by start-of-string or whitespace. Safely ignores email addresses
  /// (`user@domain`) and pure numeric tokens (`@123`).
  static String? extractProject(String text) {
    if (text.isEmpty || (!text.contains('@') && !text.contains('＠'))) {
      return null;
    }
    final sample = text.length > maxParseLength
        ? text.substring(0, maxParseLength)
        : text;
    for (final match in _inlineProjectPattern.allMatches(sample)) {
      final raw = match.group(1);
      if (raw == null) continue;
      final cleaned = raw.replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
      if (cleaned.isEmpty || _digitsOnlyPattern.hasMatch(cleaned)) continue;
      return cleaned;
    }
    return null;
  }

  /// Extracts an explicit quadrant priority (`1`–`4`) from standalone `!1`..`!4`
  /// (or full-width `！1`..`！4`) tokens bounded by whitespace or string ends.
  static int? extractPriority(String text) {
    if (text.isEmpty || (!text.contains('!') && !text.contains('！'))) {
      return null;
    }
    final sample = text.length > maxParseLength
        ? text.substring(0, maxParseLength)
        : text;
    final match = _inlinePriorityPattern.firstMatch(sample);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static final _checklistBulletPattern = RegExp(
    r'^(?:[-*•▪▫]\s+(?:\[\s*\]\s+)?|\[\s*\]\s+|\d{1,2}[.、)]\s+)(.+)$',
  );
  static final _trailingColonPattern = RegExp(r'[:：]\s*$');

  /// Extracts a clean title and inline checklist items when a multi-line note
  /// starts with a non-bullet heading followed by at least 2 bullet/numbered
  /// lines (e.g. `- 牛奶\n- 鸡蛋`). Single-line inputs or ordinary paragraphs
  /// return `null` without altering capture behavior.
  static ({String title, List<String> items})? extractChecklist(
    String text, {
    int maxItems = 20,
  }) {
    if (maxItems <= 0 || (!text.contains('\n') && !text.contains('\r'))) {
      return null;
    }
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    if (lines.length < 3) return null;
    if (_checklistBulletPattern.hasMatch(lines.first)) return null;
    final title = lines.first.replaceFirst(_trailingColonPattern, '').trim();
    if (title.isEmpty) return null;
    final items = <String>[];
    final seen = <String>{};
    for (var i = 1; i < lines.length; i++) {
      final match = _checklistBulletPattern.firstMatch(lines[i]);
      if (match == null) return null;
      final rawItem = match.group(1)!.trim();
      if (rawItem.isEmpty) continue;
      final clamped = rawItem.runes.length > 120
          ? String.fromCharCodes(rawItem.runes.take(120)).trim()
          : rawItem;
      if (clamped.isEmpty) continue;
      if (seen.add(clamped.toLowerCase())) {
        items.add(clamped);
        if (items.length >= maxItems) break;
      }
    }
    if (items.length < 2) return null;
    return (title: title, items: items);
  }
}
