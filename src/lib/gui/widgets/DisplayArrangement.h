// SPDX-License-Identifier: GPL-2.0-only WITH LicenseRef-OpenSSL-Exception
#pragma once

#include <QFileSystemWatcher>
#include <QWidget>

class DisplayArrangement final : public QWidget
{
  Q_OBJECT
public:
  explicit DisplayArrangement(const QString &directory, QWidget *parent = nullptr);
  bool available() const
  {
    return !m_panels.isEmpty();
  }
  bool modified() const;
  bool connected() const;
  void setComputerNames(const QString &server, const QString &client);
  void reset();
  bool save();

Q_SIGNALS:
  void changed();

protected:
  void paintEvent(QPaintEvent *) override;
  void mousePressEvent(QMouseEvent *) override;
  void mouseMoveEvent(QMouseEvent *) override;
  void mouseReleaseEvent(QMouseEvent *) override;
  void keyPressEvent(QKeyEvent *) override;

private:
  struct Panel
  {
    QRect rect;
    QString name;
    bool client;
    QString id;
    QPoint saved;
  };

  void reload();
  QPoint snap(QPoint proposed) const;
  QTransform projection() const;
  void moveDisplay(QPoint origin);
  QString m_serverName, m_clientName;
  QString m_directory;
  QFileSystemWatcher m_watcher;
  QString m_profile;
  QList<Panel> m_panels;
  QPoint m_base;
  QByteArray m_snapshot;
  QPoint m_initial;
  QPointF m_press;
  QTransform m_projection;
  int m_selected = -1;
  bool m_drag = false;
};
