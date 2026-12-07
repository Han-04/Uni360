import 'package:supabase_flutter/supabase_flutter.dart';

LocalStorage browserSessionStorage(Uri project) => const EmptyLocalStorage();

void recordBrowserSessionActivity(LocalStorage storage, DateTime time) {}

DateTime? browserSessionActivity(LocalStorage storage) => null;
