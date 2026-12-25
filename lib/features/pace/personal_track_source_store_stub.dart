/// На web файлового хранилища нет: исходники живут в памяти до перезапуска.
library;

import 'personal_track_source_store.dart';

Future<PersonalTrackSourceStore> openPersonalTrackSourceStore() async =>
    MemoryPersonalTrackSourceStore();
