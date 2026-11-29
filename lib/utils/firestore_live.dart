import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';

/// Shares Firestore snapshot streams so multiple widgets can listen without
/// opening duplicate listeners, and recreates the source when the last
/// listener cancels (safe for tab/sheet teardown).
class FirestoreLive {
  FirestoreLive._();

  static final Map<String, Stream<QuerySnapshot>> _queries = {};
  static final Map<String, Stream<DocumentSnapshot>> _docs = {};

  static Stream<QuerySnapshot> query(String key, Query Function() create) {
    return _queries.putIfAbsent(key, () {
      return create().snapshots().asBroadcastStream(
        onCancel: (subscription) {
          _queries.remove(key);
          subscription.cancel();
        },
      );
    });
  }

  static Stream<DocumentSnapshot> doc(String path) {
    return _docs.putIfAbsent(path, () {
      return FirebaseFirestore.instance.doc(path).snapshots().asBroadcastStream(
        onCancel: (subscription) {
          _docs.remove(path);
          subscription.cancel();
        },
      );
    });
  }
}

/// Owns a Firestore stream for the widget lifetime so `build()` does not
/// allocate a new [Stream] on every rebuild.
class CachedStreamBuilder<T> extends StatefulWidget {
  const CachedStreamBuilder({
    super.key,
    required this.streamKey,
    required this.streamFactory,
    required this.builder,
    this.initialData,
  });

  final String streamKey;
  final Stream<T> Function() streamFactory;
  final AsyncWidgetBuilder<T> builder;
  final T? initialData;

  @override
  State<CachedStreamBuilder<T>> createState() => _CachedStreamBuilderState<T>();
}

class _CachedStreamBuilderState<T> extends State<CachedStreamBuilder<T>> {
  late Stream<T> _stream;

  @override
  void initState() {
    super.initState();
    _stream = widget.streamFactory();
  }

  @override
  void didUpdateWidget(covariant CachedStreamBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.streamKey != widget.streamKey) {
      _stream = widget.streamFactory();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<T>(
      stream: _stream,
      initialData: widget.initialData,
      builder: widget.builder,
    );
  }
}
