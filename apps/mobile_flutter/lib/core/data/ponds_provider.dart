import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_repository.dart';

final pondsProvider = FutureProvider(
  (ref) => ref.watch(appRepositoryProvider).farmerPonds(),
);
