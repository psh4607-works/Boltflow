// SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
#include "common/Settings.h"
#include "gui/dialogs/ServerConfigDialog.h"
#include "gui/widgets/DisplayArrangement.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QPushButton>
#include <QTabWidget>
#include <QTemporaryDir>
#include <QTest>
#include <QTranslator>

class DisplayArrangementTests : public QObject
{
  Q_OBJECT

private Q_SLOTS:
  void dragSnapSaveAndDisconnect()
  {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    const auto profile = QString(64, 'b') + ".json";
    const auto json = QString(R"({"pid":%1,"profile":"%2","map":{"x":-252,"y":-1440,
      "server":[{"name":"Built-in Retina Display","x":0,"y":0,"w":2056,"h":1329}],
      "client":[{"id":"C1","name":"External","x":0,"y":0,"w":2560,"h":1440},
                {"id":"C2","name":"Built-in Retina Display","x":-1512,"y":0,"w":1512,"h":982}]}})")
                          .arg(QCoreApplication::applicationPid())
                          .arg(profile);
    QFile current(dir.filePath("current.json"));
    QVERIFY(current.open(QIODevice::WriteOnly));
    current.write(json.toUtf8());
    current.close();
    DisplayArrangement canvas(dir.path());
    canvas.resize(680, 460);
    QVERIFY(canvas.available());
    QVERIFY(!canvas.modified());
    const auto preview = qEnvironmentVariable("DESKFLOW_TEST_PREVIEW");
    if (!preview.isEmpty())
      QVERIFY(canvas.grab().save(preview));
    const auto drag = [&](QPointF to) {
      const QPointF from(160, 125);
      QMouseEvent down(QEvent::MouseButtonPress, from, from, Qt::LeftButton, Qt::LeftButton, Qt::NoModifier);
      QMouseEvent move(QEvent::MouseMove, to, to, Qt::NoButton, Qt::LeftButton, Qt::NoModifier);
      QMouseEvent up(QEvent::MouseButtonRelease, to, to, Qt::LeftButton, Qt::NoButton, Qt::NoModifier);
      QApplication::sendEvent(&canvas, &down);
      QApplication::sendEvent(&canvas, &move);
      QApplication::sendEvent(&canvas, &up);
    };
    drag({189, 316});
    QVERIFY(canvas.modified());
    canvas.reset();
    QVERIFY(!canvas.modified());
    drag({189, 316});
    QVERIFY(canvas.modified());
    QVERIFY(canvas.save());
    QFile saved(dir.filePath(profile));
    QVERIFY(saved.open(QIODevice::ReadOnly));
    const auto coords = QJsonDocument::fromJson(saved.readAll()).object();
    const auto positions = coords.value("positions").toObject();
    QCOMPARE(positions.value("C1").toObject().value("x").toInt(), -252);
    QCOMPARE(positions.value("C1").toObject().value("y").toInt(), -1440);
    QCOMPARE(positions.value("C2").toObject().value("x").toInt(), -1512);
    QCOMPARE(positions.value("C2").toObject().value("y").toInt(), 173);
    if (!preview.isEmpty())
      QVERIFY(canvas.grab().save(preview + ".step.png"));
    QVERIFY(current.remove());
    QTRY_VERIFY(!canvas.available());
    QVERIFY(!canvas.modified());
  }

  void serverConfigurationOffersDisplaysInAutomaticMode()
  {
    QTemporaryDir dir;
    QVERIFY(dir.isValid());
    Settings::setSettingsFile(dir.filePath("test.conf"));
    Settings::setStateFile(dir.filePath("test.state"));
    Settings::setValue(Settings::Mac::ThunderboltAuto, true);
    QTranslator ko;
    if (ko.load(
            QDir::currentPath() +
            "/build-personal/bin/DeskflowPersonal.app/Contents/Resources/translations/deskflow_ko.qm"
        ))
      qApp->installTranslator(&ko);
    ServerConfig config;
    ServerConfigDialog dialog(nullptr, config);
    auto *tabs = dialog.findChild<QTabWidget *>("tabWidget");
    QVERIFY(tabs);
    QVERIFY(dialog.findChild<QWidget *>("displayArrangement"));
    QCOMPARE(tabs->count(), 3);
    QCOMPARE(tabs->currentWidget()->objectName(), "tabComputers");
    auto *canvas = tabs->currentWidget()->findChild<DisplayArrangement *>();
    auto *manage = tabs->currentWidget()->findChild<QPushButton *>("manageComputers");
    auto *grid = tabs->currentWidget()->findChild<QWidget *>("computerSetupView");
    QVERIFY(canvas && manage && grid);
    QVERIFY(canvas->isVisibleTo(tabs->currentWidget()));
    QVERIFY(!grid->isVisibleTo(tabs->currentWidget()));
    const auto preview = qEnvironmentVariable("DESKFLOW_TEST_PREVIEW");
    if (!preview.isEmpty())
      QVERIFY(dialog.grab().save(preview + ".dialog.png"));
    manage->click();
    QVERIFY(!canvas->isVisibleTo(tabs->currentWidget()));
    QVERIFY(grid->isVisibleTo(tabs->currentWidget()));
    manage->click();
    QVERIFY(canvas->isVisibleTo(tabs->currentWidget()));
  }
};
QTEST_MAIN(DisplayArrangementTests)
#include "DisplayArrangementTests.moc"
