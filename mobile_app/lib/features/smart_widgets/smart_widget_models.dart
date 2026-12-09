/// Supported smart contextual widget types in NEO.
enum SmartWidgetType {
  weather,
  calendar,
  reminder,
  search,
  health,
  navigation,
  email,
}

/// Base validated data payload for context-aware Smart Interactive Widgets.
/// When [isConnected] is false, widgets render an honest unconnected / authorization notice
/// without inventing mock values.
sealed class SmartWidgetData {
  const SmartWidgetData({
    required this.type,
    required this.isConnected,
    this.unconnectedReason,
  });

  final SmartWidgetType type;
  final bool isConnected;
  final String? unconnectedReason;
}

class WeatherWidgetData extends SmartWidgetData {
  const WeatherWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    this.location,
    this.temperature,
    this.condition,
    this.humidity,
    this.windSpeed,
    this.forecastSummary,
  }) : super(type: SmartWidgetType.weather);

  final String? location;
  final String? temperature;
  final String? condition;
  final String? humidity;
  final String? windSpeed;
  final String? forecastSummary;
}

class CalendarWidgetData extends SmartWidgetData {
  const CalendarWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    this.events = const <CalendarEventSummary>[],
  }) : super(type: SmartWidgetType.calendar);

  final List<CalendarEventSummary> events;
}

class CalendarEventSummary {
  const CalendarEventSummary({
    required this.title,
    required this.dateLabel,
    required this.timeLabel,
    required this.attendees,
    this.meetLinkAvailable = false,
  });

  final String title;
  final String dateLabel;
  final String timeLabel;
  final List<String> attendees;
  final bool meetLinkAvailable;
}

class ReminderWidgetData extends SmartWidgetData {
  const ReminderWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    required this.id,
    required this.title,
    required this.dueLabel,
    this.isCompleted = false,
  }) : super(type: SmartWidgetType.reminder);

  final String id;
  final String title;
  final String dueLabel;
  final bool isCompleted;

  ReminderWidgetData copyWith({
    String? title,
    String? dueLabel,
    bool? isCompleted,
  }) {
    return ReminderWidgetData(
      isConnected: isConnected,
      unconnectedReason: unconnectedReason,
      id: id,
      title: title ?? this.title,
      dueLabel: dueLabel ?? this.dueLabel,
      isCompleted: isCompleted ?? this.isCompleted,
    );
  }
}

class SearchSourceItem {
  const SearchSourceItem({
    required this.title,
    required this.domain,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String domain;
  final String url;
  final String snippet;
}

class SearchWidgetData extends SmartWidgetData {
  const SearchWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    required this.query,
    this.aiSummary,
    this.sources = const <SearchSourceItem>[],
    this.relatedQuestions = const <String>[],
  }) : super(type: SmartWidgetType.search);

  final String query;
  final String? aiSummary;
  final List<SearchSourceItem> sources;
  final List<String> relatedQuestions;
}

class HealthWidgetData extends SmartWidgetData {
  const HealthWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    this.steps,
    this.sleep,
    this.activitySummary,
    this.trendLabel,
  }) : super(type: SmartWidgetType.health);

  final String? steps;
  final String? sleep;
  final String? activitySummary;
  final String? trendLabel;
}

class NavigationWidgetData extends SmartWidgetData {
  const NavigationWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    this.destination,
    this.routeSummary,
    this.estimatedDuration,
  }) : super(type: SmartWidgetType.navigation);

  final String? destination;
  final String? routeSummary;
  final String? estimatedDuration;
}

class EmailWidgetData extends SmartWidgetData {
  const EmailWidgetData({
    required super.isConnected,
    super.unconnectedReason,
    this.sender,
    this.subject,
    this.receivedDate,
    this.summary,
  }) : super(type: SmartWidgetType.email);

  final String? sender;
  final String? subject;
  final String? receivedDate;
  final String? summary;
}
