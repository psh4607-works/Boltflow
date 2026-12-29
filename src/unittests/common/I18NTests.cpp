/*
 * Deskflow -- mouse and keyboard sharing utility
 * SPDX-FileCopyrightText: (C) 2025 Chris Rizzitello <sithlord48@gmail.com>
 * SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
 */

#include "I18NTests.h"

#include "common/I18N.h"
#include "common/Settings.h"
#include <QDir>
#include <QFile>
#include <QRegularExpression>
#include <QSettings>
#include <QSignalSpy>
#include <QTranslator>
#include <QXmlStreamReader>

void I18NTests::initTestCase()
{
  QFile oldSettings(m_settingsFile);
  if (oldSettings.exists())
    oldSettings.remove();
  Settings::setSettingsFile(m_settingsFile);
  Settings::setStateFile(m_stateFile);

  m_myTDir = QStringLiteral("%1/translations").arg(QCoreApplication::applicationDirPath());
  const auto srcTDir = QStringLiteral("%1/../../../translations").arg(QCoreApplication::applicationDirPath());

  QDir dir;
  if (dir.exists(m_myTDir)) {
    dir.setPath(m_myTDir);
    dir.removeRecursively();
  }

  dir.mkdir(m_myTDir);
  dir.setPath(srcTDir);
  for (const auto &file : dir.entryList({"deskflow_*.qm"}, QDir::Files, QDir::Name)) {
    QFile::copy(QStringLiteral("%1/%2").arg(srcTDir, file), QStringLiteral("%1/%2").arg(m_myTDir, file));
    QVERIFY(QFile::exists(QStringLiteral("%1/%2").arg(m_myTDir, file)));
  }
}

void I18NTests::creationTest()
{
  QVERIFY(I18N::instance());
}

void I18NTests::detectedLangTest()
{
  for (const auto &lang : I18N::detectedLanguages())
    QVERIFY(m_langMap.contains(lang));
}

void I18NTests::check639NameTest_validMapValues()
{
  for (const auto &lang : m_langMap.keys())
    QCOMPARE(I18N::nativeTo639Name(lang), m_langMap.value(lang));
}

void I18NTests::check639NameTest_invalidName()
{
  QCOMPARE(I18N::nativeTo639Name("INVALID"), QString());
}

void I18NTests::toNativeNameTest_validMapValues()
{
  for (const auto &lang : m_langMap.values())
    QCOMPARE(I18N::toNativeName(lang), m_langMap.key(lang));
}

void I18NTests::toNativeNameTest_invalidName()
{
  QCOMPARE(I18N::toNativeName("INVALID"), QString());
}

void I18NTests::setLangTest_validLangs()
{
  // make sure we are not staring with our language set to the maps last value
  // ensures a languageChanged signal will be emited for each itteration of the testing loop
  I18N::setLanguage(m_langMap.value(m_langMap.lastKey()));
  QSignalSpy spy(I18N::instance(), &I18N::languageChanged);
  for (const auto &lang : m_langMap.values()) {
    I18N::setLanguage(lang);
    QCOMPARE(I18N::currentLanguage(), lang);
  }
  QCOMPARE(spy.count(), m_langMap.count());
}

void I18NTests::setLangTest_invalidLang()
{
  QSignalSpy spy(I18N::instance(), &I18N::languageChanged);
  I18N::setLanguage("INVALID-LANGUAGE");
  QCOMPARE(spy.count(), 0);
}

void I18NTests::setLangTest_currentLang()
{
  QSignalSpy spy(I18N::instance(), &I18N::languageChanged);
  I18N::setLanguage(I18N::currentLanguage());
  QCOMPARE(spy.count(), 0);
}

void I18NTests::reDetectTest()
{
  QSignalSpy spy(I18N::instance(), &I18N::languagesChanged);

  I18N::reDetectLanguages();
  QCOMPARE(spy.count(), 0);

  QFile::remove(QStringLiteral("%1/deskflow_en.qm").arg(m_myTDir));

  I18N::reDetectLanguages();
  QCOMPARE(spy.count(), 1);
}

void I18NTests::boltflowLanguagePolicy()
{
  if (!Settings::personalBuild())
    QSKIP("Boltflow only");
  QCOMPARE(I18N::currentLanguage(), QStringLiteral("en"));
  QCOMPARE(I18N::detectedLanguages().mid(0, 2), QStringList({"English", "한국어"}));
  QSettings external(Settings::settingsFile(), QSettings::IniFormat);
  for (const auto &code : {"ko", "ja", "unsupported", "es", "en"}) {
    external.setValue(Settings::Core::Language, code);
    external.sync();
    QTRY_COMPARE(I18N::currentLanguage(), QString(code) == "unsupported" ? QString("en") : QString(code));
  }
}

void I18NTests::boltflowCatalogs()
{
  if (!Settings::personalBuild())
    QSKIP("Boltflow only");
  for (const auto &code : m_langMap.values()) {
    I18N::setLanguage(code);
    QCOMPARE(I18N::currentLanguage(), code);
    const auto stop = QCoreApplication::translate("WindowShare", "Stop Sharing");
    QCOMPARE(stop == "Stop Sharing", code == "en");
    QCOMPARE(QCoreApplication::translate("WindowShare", "Untranslated sample"), QString("Untranslated sample"));
  }
  I18N::setLanguage("en");
}

void I18NTests::translatedMessages()
{
  if (!Settings::personalBuild())
    QSKIP("Boltflow only");

  QFile index(QCoreApplication::applicationDirPath() + "/../../../translations/messages.ts");
  QVERIFY(index.open(QIODevice::ReadOnly));
  const auto messages = index.readAll();
  const QRegularExpression placeholder("%(?:L?\\d+|n)");
  QStringList failures;
  for (const auto &code : m_langMap.values()) {
    if (code == "en")
      continue; // The source text is the English fallback.
    QTranslator catalog;
    QVERIFY(catalog.load(m_myTDir + "/deskflow_" + code + ".qm"));
    QXmlStreamReader xml(messages);
    QByteArray context;
    int swiftMessages = 0;
    while (!xml.atEnd()) {
      if (xml.readNext() != QXmlStreamReader::StartElement)
        continue;
      if (xml.name() == u"name") {
        context = xml.readElementText().toUtf8();
      } else if (xml.name() == u"source") {
        const auto source = xml.readElementText();
        const auto translated = catalog.translate(context.constData(), source.toUtf8().constData(), nullptr, 1);
        if (context == "WindowShare")
          ++swiftMessages;
        const auto label = code + "/" + context + ": " + source;
        if (translated.isEmpty())
          failures.append(label);
        auto tokens = placeholder.globalMatch(source);
        while (tokens.hasNext()) {
          const auto token = tokens.next().captured();
          if (!translated.contains(token) && token != "%n")
            failures.append(label + " missing " + token);
        }
      }
    }
    QVERIFY2(!xml.hasError(), qPrintable(xml.errorString()));
    QVERIFY(swiftMessages > 0);
  }
  QVERIFY2(failures.isEmpty(), qPrintable(failures.join("\n")));
}

QTEST_MAIN(I18NTests)
