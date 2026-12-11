import 'dart:convert';

enum DashboardModule { activeRoutes, tokenUsage, quotas }

const dashboardModules = [
  DashboardModule.activeRoutes,
  DashboardModule.tokenUsage,
  DashboardModule.quotas,
];

class DashboardPreferences {
  const DashboardPreferences({required this.order, required this.hidden});

  static const defaults = DashboardPreferences(
    order: dashboardModules,
    hidden: {},
  );

  final List<DashboardModule> order;
  final Set<DashboardModule> hidden;

  bool isVisible(DashboardModule module) => !hidden.contains(module);

  DashboardPreferences reorder({required int from, required int to}) {
    if (from < 0 || from >= order.length || to < 0 || to > order.length) {
      return this;
    }
    final next = List<DashboardModule>.of(order);
    var destination = to;
    if (destination > from) destination--;
    final item = next.removeAt(from);
    next.insert(destination, item);
    return DashboardPreferences(order: List.unmodifiable(next), hidden: hidden);
  }

  DashboardPreferences setVisible(DashboardModule module, bool visible) {
    final next = Set<DashboardModule>.of(hidden);
    if (visible) {
      next.remove(module);
    } else {
      next.add(module);
    }
    return DashboardPreferences(order: order, hidden: Set.unmodifiable(next));
  }

  String encode() => jsonEncode({
    'order': order.map((module) => module.name).toList(),
    'hidden': hidden.map((module) => module.name).toList(),
  });

  factory DashboardPreferences.decode(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      return defaults;
    }
    if (decoded is! Map<String, dynamic>) return defaults;

    final parsedOrder = <DashboardModule>[];
    final rawOrder = decoded['order'];
    if (rawOrder is List) {
      for (final value in rawOrder) {
        final module = _moduleFromName(value);
        if (module != null && !parsedOrder.contains(module)) {
          parsedOrder.add(module);
        }
      }
    }
    for (final module in dashboardModules) {
      if (!parsedOrder.contains(module)) parsedOrder.add(module);
    }

    final hidden = <DashboardModule>{};
    final rawHidden = decoded['hidden'];
    if (rawHidden is List) {
      for (final value in rawHidden) {
        final module = _moduleFromName(value);
        if (module != null) hidden.add(module);
      }
    }
    return DashboardPreferences(
      order: List.unmodifiable(parsedOrder),
      hidden: Set.unmodifiable(hidden),
    );
  }
}

DashboardModule? _moduleFromName(Object? value) {
  if (value is! String) return null;
  for (final module in DashboardModule.values) {
    if (module.name == value) return module;
  }
  return null;
}
