import 'package:flutter/material.dart';

import '../app/theme.dart';
import 'ice_filter_popover.dart';

const pickerTextStyle = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w500,
  height: 1.35,
  letterSpacing: 0,
);

const iceActionSheetMaxWidth = 640.0;

Future<T?> showIceActionSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = iceActionSheetMaxWidth,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: IceShellColors.of(context).sheet,
    constraints: BoxConstraints(maxWidth: maxWidth),
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: iceActionSheetMaxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: builder(context),
            ),
          ),
        ),
      ),
    ),
  );
}

class IcePickerGroup extends StatelessWidget {
  const IcePickerGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final shell = IceShellColors.of(context);
    return ListTileTheme.merge(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      minLeadingWidth: 20,
      horizontalTitleGap: 12,
      minTileHeight: 52,
      titleTextStyle: pickerTextStyle.copyWith(color: shell.ink),
      iconColor: shell.muted,
      child: IceGroupedOptionList(
        children: [
          for (final child in children)
            Material(type: MaterialType.transparency, child: child),
        ],
      ),
    );
  }
}
