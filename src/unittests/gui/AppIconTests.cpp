/*
 * Deskflow -- mouse and keyboard sharing utility
 * SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
 */

#include "gui/StyleUtils.h"

#include <QTest>

class AppIconTests : public QObject
{
  Q_OBJECT

private Q_SLOTS:
  void renderMenuBarIcon_data()
  {
    QTest::addColumn<QString>("theme");
    QTest::addColumn<bool>("symbolic");
    QTest::newRow("light-color") << QStringLiteral("light") << false;
    QTest::newRow("light-symbolic") << QStringLiteral("light") << true;
    QTest::newRow("dark-color") << QStringLiteral("dark") << false;
    QTest::newRow("dark-symbolic") << QStringLiteral("dark") << true;
  }

  void renderMenuBarIcon()
  {
    QFETCH(QString, theme);
    QFETCH(bool, symbolic);
    QIcon::setThemeName(QStringLiteral("%1-%2").arg(kAppId, theme));
    const auto icon = deskflow::gui::appIcon(symbolic);
    const auto image = icon.pixmap(22, 22).toImage();
    QVERIFY(!image.isNull());
    if (QString::fromLatin1(kAppName) == QStringLiteral("Boltflow")) {
      const QIcon expected(
          symbolic ? QStringLiteral(":/boltflow/BoltflowMenu.svg") : QStringLiteral(":/boltflow/Boltflow.png")
      );
      QCOMPARE(image, expected.pixmap(22, 22).toImage());
      QVERIFY(image.pixelColor(0, 0).alpha() == 0);
    }
    for (int y = 0; y < image.height(); ++y) {
      for (int x = 0; x < image.width(); ++x) {
        if (image.pixelColor(x, y).alpha() > 0)
          return;
      }
    }
    QFAIL("Menu bar icon is fully transparent");
  }
};

QTEST_MAIN(AppIconTests)
#include "AppIconTests.moc"
