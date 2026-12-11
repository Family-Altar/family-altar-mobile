import 'package:family_altar/models/volume.dart';

/// Which volumes a search runs over — one per filter pill.
enum SearchScope {
  all,
  one,
  two,
  three;

  String get label => switch (this) {
    SearchScope.all => 'All',
    SearchScope.one => Volume.one.displayTitle,
    SearchScope.two => Volume.two.displayTitle,
    SearchScope.three => Volume.three.displayTitle,
  };

  List<Volume> get volumes => switch (this) {
    SearchScope.all => Volume.values,
    SearchScope.one => const [Volume.one],
    SearchScope.two => const [Volume.two],
    SearchScope.three => const [Volume.three],
  };
}
