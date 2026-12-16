import 'package:material_ui/material_ui.dart';

import '../app_copy.dart';

class PrimaryNavigationBar extends StatelessWidget {
  const PrimaryNavigationBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.monitor_heart_outlined),
        selectedIcon: Icon(Icons.monitor_heart_rounded),
        label: AppCopy.monitor,
      ),
      NavigationDestination(
        icon: Icon(Icons.data_usage_outlined),
        selectedIcon: Icon(Icons.data_usage_rounded),
        label: AppCopy.usage,
      ),
      NavigationDestination(
        icon: Icon(Icons.tune_outlined),
        selectedIcon: Icon(Icons.tune_rounded),
        label: AppCopy.settings,
      ),
    ],
  );
}
