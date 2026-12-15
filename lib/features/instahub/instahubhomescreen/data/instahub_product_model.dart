part of '../../InstantOrderHomeScreen.dart';
class _IndexedProduct {
  final DocumentSnapshot<Map<String,dynamic>> doc;
  const _IndexedProduct(this.doc);
  String get key => doc.reference.path;
}
