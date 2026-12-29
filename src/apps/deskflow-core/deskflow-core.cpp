/*
 * Deskflow -- mouse and keyboard sharing utility
 * SPDX-FileCopyrightText: (C) 2025 Chris Rizzitello <sithlord48@gmail.com>
 * SPDX-FileCopyrightText: (C) 2012 - 2016, 2025 - 2026 Synergy App Ltd
 * SPDX-FileCopyrightText: (C) 2002 Chris Schoeneman
 * SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
 */

#include "CoreArgParser.h"
#ifdef DESKFLOW_WINDOW_SHARING
#include "WindowTranslations.h"
#include "common/I18N.h"
#include "common/Settings.h"
#include "common/WindowSharing.h"
#include "io/StreamFilter.h"
#include "net/SecureSocket.h"
#include <QCoreApplication>

extern "C" void boltflowLanguageChanged();

const char *boltflowTranslate(const char *context, const char *source)
{
  thread_local QByteArray result;
  result = QCoreApplication::translate(context, source).toUtf8();
  return result.constData();
}

extern "C" void deskflowWindowStart(uintptr_t, const char *, const char *, const char *, int, int);
extern "C" int32_t deskflowFileDrag(int32_t, int32_t, int32_t, int32_t);
extern "C" void deskflowWindowStop(uintptr_t);
extern "C" int32_t deskflowDisplayMove(uintptr_t, int32_t, int32_t, int32_t, int32_t *, int32_t *, int32_t *, int32_t *);

static void attachWindowChannel(deskflow::IStream *stream, deskflow::WindowEdge edge)
{
  auto *filter = dynamic_cast<StreamFilter *>(stream);
  auto *socket = filter ? dynamic_cast<SecureSocket *>(filter->getStream()) : nullptr;
  QString local, peer;
  QByteArray key;
  if (!socket || !socket->windowChannel(local, peer, key))
    return;
  int files = 0;
  if (Settings::value(Settings::Server::EnableClipboard).toBool()) {
    if (!Settings::value(Settings::Mac::BlockClipboardSend).toBool())
      files |= 1;
    if (!Settings::value(Settings::Mac::BlockClipboardReceive).toBool())
      files |= 2;
  }
  deskflowWindowStart(
      reinterpret_cast<uintptr_t>(stream), qPrintable(local), qPrintable(peer), key.constData(), static_cast<int>(edge), files
  );
  key.fill(0);
}
#endif

#include "arch/Arch.h"
#include "base/EventQueue.h"
#include "base/Log.h"
#include "common/Constants.h"
#include "common/ExitCodes.h"
#include "deskflow/ClientApp.h"
#include "deskflow/ServerApp.h"
#include "deskflow/ipc/CoreIpcServer.h"

#if defined(Q_OS_WIN)
#include "arch/win32/ArchMiscWindows.h"
#endif

#ifdef Q_OS_MACOS
#include "common/Settings.h"
#include "common/DirectCable.h"
#include <QHostAddress>
#endif
#include <QApplication>
#include <QFileInfo>
#include <QSharedMemory>
#include <QTextStream>
#include <QThread>

void qtMessageHandler(QtMsgType type, const QMessageLogContext &context, const QString &message)
{
  const auto utf8 = message.toUtf8();
  switch (type) {
  case QtDebugMsg:
    CLOG->print(context.file, context.line, CLOG_TAG_DEBUG "%s", utf8.constData());
    break;
  case QtInfoMsg:
    CLOG->print(context.file, context.line, CLOG_TAG_INFO "%s", utf8.constData());
    break;
  case QtWarningMsg:
    CLOG->print(context.file, context.line, CLOG_TAG_WARN "%s", utf8.constData());
    break;
  case QtCriticalMsg:
    CLOG->print(context.file, context.line, CLOG_TAG_ERR "%s", utf8.constData());
    break;
  case QtFatalMsg:
    CLOG->print(context.file, context.line, CLOG_TAG_CRIT "%s", utf8.constData());
    break;
  }
  if (type == QtFatalMsg) {
    abort();
  }
}

void showHelp(const CoreArgParser &parser)
{
  QTextStream(stdout) << parser.helpText();
}

App *createApp(const CoreArgParser &parser, EventQueue &events, const QString &processName)
{
  if (parser.serverMode()) {
    return new ServerApp(&events, processName);
  } else if (parser.clientMode()) {
    return new ClientApp(&events, processName);
  }
  return nullptr;
}

int main(int argc, char **argv)
{
#if defined(Q_OS_WIN)
  ArchMiscWindows::setInstanceWin32(GetModuleHandle(nullptr));
#endif

  QApplication::setApplicationName(QStringLiteral("%1 Core").arg(kAppName));
  QApplication app(argc, argv);

  Arch arch;
  arch.init();

  Log log;
  qInstallMessageHandler(qtMessageHandler);

  CoreArgParser parser(QCoreApplication::arguments());

  // Print any parser errors
  if (!parser.errorText().isEmpty()) {
    QTextStream(stdout) << parser.errorText() << "\n";
  }

  if (parser.help()) {
    showHelp(parser);
    return s_exitSuccess;
  }

  if (parser.version()) {
    QTextStream(stdout) << parser.versionText();
    return s_exitSuccess;
  }

  // Before we check any more args we need to check for a duplicate process.
  // Create a shared memory segment with a unique key
  // This is to prevent a new instance from running if one is already running
  QSharedMemory sharedMemory(kCoreBinName);

  // Attempt to attach first and detach in order to clean up stale shm chunks
  // This can happen if the previous instance was killed or crashed
  if (sharedMemory.attach())
    sharedMemory.detach();

  if (!sharedMemory.create(1) && parser.singleInstanceOnly()) {
    LOG_WARN("an instance of deskflow core is already running");
    return s_exitDuplicate;
  }

  parser.parse();

#ifdef Q_OS_MACOS
  if (Settings::personalBuild() && qEnvironmentVariableIsSet("DESKFLOW_TB_ADDRESS")) {
    const QHostAddress address(qEnvironmentVariable("DESKFLOW_TB_ADDRESS"));
    const auto port = qEnvironmentVariable("DESKFLOW_TB_PORT").toUShort();
    const auto local = qEnvironmentVariable("DESKFLOW_TB_LOCAL4");
    const int index = qEnvironmentVariableIntValue("DESKFLOW_TB_INDEX4");
    qunsetenv("DESKFLOW_TB_LOCAL4");
    qunsetenv("DESKFLOW_TB_INDEX4");
    const bool ipv6 = address.protocol() == QAbstractSocket::IPv6Protocol && address.isLinkLocal() && address.scopeId() == "bridge0";
    const bool ipv4 = deskflow::DirectCable::validAddress(address);
    if (!port || (!ipv6 && !ipv4))
      return s_exitFailed;
    if (ipv4 || (parser.serverMode() && !local.isEmpty())) {
      const auto cable = deskflow::DirectCable::find();
      const bool current = index > 0 && cable.index == index && cable.address == local;
      if (ipv4 && (!current || parser.serverMode() != (address.toString() == local)))
        return s_exitFailed;
      if (current)
        arch.setDirectInterface(index, ipv6 ? local.toStdString() : std::string());
    }
    Settings::useThunderboltEndpoint(parser.serverMode(), address.toString(), port);
#ifdef DESKFLOW_WINDOW_SHARING
    QObject::connect(I18N::instance(), &I18N::languageChanged, &app, [] { boltflowLanguageChanged(); });
    deskflow::startWindowSharing = attachWindowChannel;
    deskflow::displayMove = deskflowDisplayMove;
    deskflow::fileDrag = deskflowFileDrag;
    deskflow::stopWindowSharing = [](deskflow::IStream *stream) {
      deskflowWindowStop(reinterpret_cast<uintptr_t>(stream));
    };
#endif
    qunsetenv("DESKFLOW_TB_ADDRESS");
    qunsetenv("DESKFLOW_TB_PORT");
  }
#endif

  EventQueue events;
  const auto processName = QFileInfo(argv[0]).fileName();

  App *coreApp = createApp(parser, events, processName);

  const auto ipcServer = new deskflow::core::ipc::CoreIpcServer(&app); // NOSONAR - Qt managed
  QObject::connect(
      ipcServer, &deskflow::core::ipc::IpcServer::stopProcessRequested, coreApp, &App::quit, Qt::DirectConnection
  );
  ipcServer->listen();

  QThread coreThread;
  QObject::connect(&coreThread, &QThread::finished, &app, &QApplication::quit);
  coreApp->run(coreThread);

  int exitCode = QApplication::exec();
  coreThread.wait();

  if (exitCode == s_exitSuccess) {
    exitCode = coreApp->getExitCode();
  }
  delete coreApp;

  LOG_DEBUG("core exited, code: %d", exitCode);
  return exitCode;
}
