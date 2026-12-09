# -*- coding: utf-8 -*-

################################################################################
## Form generated from reading UI file 'login_ddrparam.ui'
##
## Created by: Qt User Interface Compiler version 6.4.0
##
## WARNING! All changes made in this file will be lost when recompiling UI file!
################################################################################

from PySide6.QtCore import (QCoreApplication, QDate, QDateTime, QLocale,
    QMetaObject, QObject, QPoint, QRect,
    QSize, QTime, QUrl, Qt)
from PySide6.QtGui import (QBrush, QColor, QConicalGradient, QCursor,
    QFont, QFontDatabase, QGradient, QIcon,
    QImage, QKeySequence, QLinearGradient, QPainter,
    QPalette, QPixmap, QRadialGradient, QTransform)
from PySide6.QtWidgets import (QApplication, QHeaderView, QLabel, QLineEdit,
    QMainWindow, QMenuBar, QPushButton, QRadioButton,
    QSizePolicy, QStatusBar, QTableWidget, QTableWidgetItem,
    QWidget)

class Ui_ddrparam(object):
    def setupUi(self, ddrparam):
        if not ddrparam.objectName():
            ddrparam.setObjectName(u"ddrparam")
        ddrparam.resize(1179, 913)
        self.centralwidget = QWidget(ddrparam)
        self.centralwidget.setObjectName(u"centralwidget")
        self.pushButton_db_con = QPushButton(self.centralwidget)
        self.pushButton_db_con.setObjectName(u"pushButton_db_con")
        self.pushButton_db_con.setGeometry(QRect(400, 30, 75, 23))
        self.lineEdit_ddrbin = QLineEdit(self.centralwidget)
        self.lineEdit_ddrbin.setObjectName(u"lineEdit_ddrbin")
        self.lineEdit_ddrbin.setGeometry(QRect(10, 30, 341, 21))
        self.pushButton_db_gen = QPushButton(self.centralwidget)
        self.pushButton_db_gen.setObjectName(u"pushButton_db_gen")
        self.pushButton_db_gen.setGeometry(QRect(540, 30, 141, 23))
        self.pushButton_lpddr4 = QPushButton(self.centralwidget)
        self.pushButton_lpddr4.setObjectName(u"pushButton_lpddr4")
        self.pushButton_lpddr4.setGeometry(QRect(170, 90, 75, 23))
        self.pushButton_lpddr4x = QPushButton(self.centralwidget)
        self.pushButton_lpddr4x.setObjectName(u"pushButton_lpddr4x")
        self.pushButton_lpddr4x.setGeometry(QRect(250, 90, 75, 23))
        self.pushButton_lpddr5 = QPushButton(self.centralwidget)
        self.pushButton_lpddr5.setObjectName(u"pushButton_lpddr5")
        self.pushButton_lpddr5.setGeometry(QRect(90, 90, 75, 23))
        self.lineEdit_loader = QLineEdit(self.centralwidget)
        self.lineEdit_loader.setObjectName(u"lineEdit_loader")
        self.lineEdit_loader.setGeometry(QRect(10, 60, 341, 21))
        self.pushButton_ld_gen = QPushButton(self.centralwidget)
        self.pushButton_ld_gen.setObjectName(u"pushButton_ld_gen")
        self.pushButton_ld_gen.setGeometry(QRect(540, 60, 141, 23))
        self.pushButton_ld_con = QPushButton(self.centralwidget)
        self.pushButton_ld_con.setObjectName(u"pushButton_ld_con")
        self.pushButton_ld_con.setGeometry(QRect(400, 60, 75, 23))
        self.pushButton_db_sel = QPushButton(self.centralwidget)
        self.pushButton_db_sel.setObjectName(u"pushButton_db_sel")
        self.pushButton_db_sel.setGeometry(QRect(350, 30, 31, 21))
        self.pushButton_ld_sel = QPushButton(self.centralwidget)
        self.pushButton_ld_sel.setObjectName(u"pushButton_ld_sel")
        self.pushButton_ld_sel.setGeometry(QRect(350, 60, 31, 21))
        self.pushButton_common = QPushButton(self.centralwidget)
        self.pushButton_common.setObjectName(u"pushButton_common")
        self.pushButton_common.setGeometry(QRect(10, 90, 75, 23))
        self.tableWidget = QTableWidget(self.centralwidget)
        self.tableWidget.setObjectName(u"tableWidget")
        self.tableWidget.setGeometry(QRect(10, 120, 1151, 741))
        self.pushButton_ddr3 = QPushButton(self.centralwidget)
        self.pushButton_ddr3.setObjectName(u"pushButton_ddr3")
        self.pushButton_ddr3.setGeometry(QRect(570, 90, 75, 23))
        self.pushButton_lpddr3 = QPushButton(self.centralwidget)
        self.pushButton_lpddr3.setObjectName(u"pushButton_lpddr3")
        self.pushButton_lpddr3.setGeometry(QRect(330, 90, 75, 23))
        self.pushButton_ddr4 = QPushButton(self.centralwidget)
        self.pushButton_ddr4.setObjectName(u"pushButton_ddr4")
        self.pushButton_ddr4.setGeometry(QRect(490, 90, 75, 23))
        self.pushButton_ddr2 = QPushButton(self.centralwidget)
        self.pushButton_ddr2.setObjectName(u"pushButton_ddr2")
        self.pushButton_ddr2.setGeometry(QRect(650, 90, 75, 23))
        self.pushButton_lpddr2 = QPushButton(self.centralwidget)
        self.pushButton_lpddr2.setObjectName(u"pushButton_lpddr2")
        self.pushButton_lpddr2.setGeometry(QRect(410, 90, 75, 23))
        self.pushButton_all = QPushButton(self.centralwidget)
        self.pushButton_all.setObjectName(u"pushButton_all")
        self.pushButton_all.setGeometry(QRect(1080, 90, 75, 23))
        self.label_chip_name = QLabel(self.centralwidget)
        self.label_chip_name.setObjectName(u"label_chip_name")
        self.label_chip_name.setGeometry(QRect(10, 10, 331, 16))
        self.label_rk_logo = QLabel(self.centralwidget)
        self.label_rk_logo.setObjectName(u"label_rk_logo")
        self.label_rk_logo.setGeometry(QRect(1070, 40, 93, 45))
        self.lineEdit_pack_param = QLineEdit(self.centralwidget)
        self.lineEdit_pack_param.setObjectName(u"lineEdit_pack_param")
        self.lineEdit_pack_param.setGeometry(QRect(700, 60, 311, 20))
        self.radioButton = QRadioButton(self.centralwidget)
        self.radioButton.setObjectName(u"radioButton")
        self.radioButton.setGeometry(QRect(700, 30, 171, 21))
        self.pushButton_return = QPushButton(self.centralwidget)
        self.pushButton_return.setObjectName(u"pushButton_return")
        self.pushButton_return.setGeometry(QRect(1080, 10, 75, 23))
        ddrparam.setCentralWidget(self.centralwidget)
        self.menubar = QMenuBar(ddrparam)
        self.menubar.setObjectName(u"menubar")
        self.menubar.setGeometry(QRect(0, 0, 1179, 22))
        ddrparam.setMenuBar(self.menubar)
        self.statusbar = QStatusBar(ddrparam)
        self.statusbar.setObjectName(u"statusbar")
        ddrparam.setStatusBar(self.statusbar)

        self.retranslateUi(ddrparam)

        QMetaObject.connectSlotsByName(ddrparam)
    # setupUi

    def retranslateUi(self, ddrparam):
        ddrparam.setWindowTitle(QCoreApplication.translate("ddrparam", u"MainWindow", None))
        self.pushButton_db_con.setText(QCoreApplication.translate("ddrparam", u"\u786e\u5b9a", None))
        self.lineEdit_ddrbin.setText("")
        self.lineEdit_ddrbin.setPlaceholderText(QCoreApplication.translate("ddrparam", u"\u8bf7\u9009\u62e9\u6216\u8f93\u5165\u6587\u4ef6\u8def\u5f84", None))
        self.pushButton_db_gen.setText(QCoreApplication.translate("ddrparam", u"\u751f\u6210ddr bin", None))
        self.pushButton_lpddr4.setText(QCoreApplication.translate("ddrparam", u"LPDDR4", None))
        self.pushButton_lpddr4x.setText(QCoreApplication.translate("ddrparam", u"LPDDR4X", None))
        self.pushButton_lpddr5.setText(QCoreApplication.translate("ddrparam", u"LPDDR5", None))
        self.lineEdit_loader.setText("")
        self.lineEdit_loader.setPlaceholderText(QCoreApplication.translate("ddrparam", u"\u8bf7\u9009\u62e9\u6216\u8f93\u5165loader\u6587\u4ef6\u8def\u5f84", None))
        self.pushButton_ld_gen.setText(QCoreApplication.translate("ddrparam", u"\u751f\u6210loader", None))
        self.pushButton_ld_con.setText(QCoreApplication.translate("ddrparam", u"\u786e\u5b9a", None))
        self.pushButton_db_sel.setText(QCoreApplication.translate("ddrparam", u"...", None))
        self.pushButton_ld_sel.setText(QCoreApplication.translate("ddrparam", u"...", None))
        self.pushButton_common.setText(QCoreApplication.translate("ddrparam", u"COMMON", None))
        self.pushButton_ddr3.setText(QCoreApplication.translate("ddrparam", u"DDR3", None))
        self.pushButton_lpddr3.setText(QCoreApplication.translate("ddrparam", u"LPDDR3", None))
        self.pushButton_ddr4.setText(QCoreApplication.translate("ddrparam", u"DDR4", None))
        self.pushButton_ddr2.setText(QCoreApplication.translate("ddrparam", u"DDR2", None))
        self.pushButton_lpddr2.setText(QCoreApplication.translate("ddrparam", u"LPDDR2", None))
        self.pushButton_all.setText(QCoreApplication.translate("ddrparam", u"ALL", None))
        self.label_chip_name.setText(QCoreApplication.translate("ddrparam", u"CHIP: unknown", None))
        self.label_rk_logo.setText(QCoreApplication.translate("ddrparam", u"rockhip logo", None))
        self.radioButton.setText(QCoreApplication.translate("ddrparam", u"\u8986\u76d6\u539f\u59cb\u6587\u4ef6", None))
        self.pushButton_return.setText(QCoreApplication.translate("ddrparam", u"\u8fd4\u56de", None))
    # retranslateUi

