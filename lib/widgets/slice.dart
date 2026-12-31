import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Listen only while mounted. An unchanged row survives a full snapshot.
class Slice<S, T> extends StatefulWidget {
  const Slice(this.source, this.select, this.builder, {super.key, this.equals});
  final ValueListenable<S> source;
  final T Function(S) select;
  final Widget Function(T) builder;
  final bool Function(T, T)? equals;

  @override
  State<Slice<S, T>> createState() => _SliceState<S, T>();
}

class _SliceState<S, T> extends State<Slice<S, T>> {
  late T selected;

  @override
  void initState() {
    super.initState();
    selected = widget.select(widget.source.value);
    widget.source.addListener(_update);
  }

  @override
  void didUpdateWidget(Slice<S, T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      oldWidget.source.removeListener(_update);
      widget.source.addListener(_update);
    }
    selected = widget.select(widget.source.value);
  }

  void _update() {
    final next = widget.select(widget.source.value);
    if (widget.equals?.call(next, selected) ?? next == selected) return;
    setState(() => selected = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(selected);

  @override
  void dispose() {
    widget.source.removeListener(_update);
    super.dispose();
  }
}
