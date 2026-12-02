import 'package:console/app_exporter.dart';

class OverviewInit {
  static Future init() async {
    OverviewClient client = OverviewClient(app.di.find());
    app.di.put(client);

    OverviewRepo repo = OverviewRepo(client);
    app.di.put(repo);
  }
}
