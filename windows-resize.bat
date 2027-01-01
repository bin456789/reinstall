@echo off
mode con cp select=437 >nul

rem 这个变量会被 trans.sh 修改
rem iso 安装模式下会被设置 installer 分区的分区名
rem dd  安装模式下会保持为空
set installer_part_label=
if defined installer_part_label for /f "tokens=2" %%a in ('echo list vol ^| diskpart ^| findstr /i "\<%installer_part_label%\>"') do (echo select vol %%a & echo delete partition) | diskpart
(echo select vol %SystemDrive% & echo extend) | diskpart
del "%~f0"
