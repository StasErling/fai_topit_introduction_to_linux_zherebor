# Отчёт по практической работе №3

**Дисциплина:** Введение в ОС Linux  
**Тема:** Подсистема безопасности Linux: пользователи, права, SSH, процессы

**Университет:** Национальный исследовательский университет ИТМО  
**Факультет:** Прикладной информатики  
**Выполнил:** Жеребор С. С., TIP 1.2  
**Проверил:** Береснев А. Д.  
**Санкт-Петербург, 2026 г.**

---

## Цель работы

Освоить управление пользователями и группами Linux, права доступа и специальные биты, удалённое подключение по SSH, повышение привилегий через `su` и `sudo`, управление процессами и фоновыми заданиями. Расширить Bash-скрипт инвентаризации функциями аудита безопасности.

## Среда выполнения

| Параметр | Значение |
|---|---|
| ОС виртуальной машины | Debian 13 (trixie) |
| Платформа | VirtualBox, NAT |
| Подключение с Windows | `127.0.0.1:2221` → порт `22` Debian |
| Учётные записи | `root`, `vboxuser`, `ssz-1`, `u1`–`u5` |

## Часть 1. Стенд и подключение по паролю

Для первоначального эксперимента был разрешён вход по SSH под `root` и с использованием пароля.

### Параметры SSH-сервера

```text
logingracetime 30
maxauthtries 2
permitrootlogin yes
passwordauthentication yes
LISTEN 0      128          0.0.0.0:22        0.0.0.0:*    users:(("sshd",pid=773,fd=6)) 
LISTEN 0      128             [::]:22           [::]:*    users:(("sshd",pid=773,fd=7))
```

`LoginGraceTime` устанавливает время на авторизацию (30 с), `MaxAuthTries` ограничивает число попыток (2), `PermitRootLogin yes` разрешает прямой вход `root`, `PasswordAuthentication yes` разрешает парольную аутентификацию. SSH-сервер слушал TCP-порт 22.

### Подключённые пользователи и сетевые соединения

```text
vboxuser seat0        2026-11-16 19:45
vboxuser tty2         2026-11-16 19:45
ssz-1    sshd pts/2   2026-11-16 20:02 (10.0.2.2)
root     pts/0        2026-11-16 20:00
root     sshd pts/1   2026-11-16 19:46 (10.0.2.2)
State Recv-Q Send-Q Local Address:Port Peer Address:Port Process                                                               
ESTAB 0      0          10.0.2.15:22       10.0.2.2:21520 users:(("sshd-session",pid=2568,fd=7),("sshd-session",pid=2529,fd=7))
ESTAB 0      0          10.0.2.15:22       10.0.2.2:54690 users:(("sshd-session",pid=2264,fd=7),("sshd-session",pid=2228,fd=7))
```

По выводу `who` видны одновременные SSH-подключения `ssz-1` и `root`. Команда `ss` показывает активные TCP-соединения с портом 22. Для подключения из Windows использовался проброс порта VirtualBox:

```powershell
ssh -p 2221 root@127.0.0.1
ssh -p 2221 ssz-1@127.0.0.1
```

Передача файлов между основной системой и виртуальной машиной выполняется с помощью `scp` с указанием порта `-P 2221`.

## Часть 2. Пользователи и группы

### Создание пользователей

Скрипт `script31` принимает число пользователей и начальный номер, создаёт учётные записи вида `uN`, назначает им пароли и пропускает существующие записи. Его исходный текст приведён в [приложении 1](#приложение-1-скрипт-script31).

### Проверка пользователей и группы `project`

```text
Пользователь u1 уже существует
Пользователь u2 уже существует
Пользователь u3 уже существует
Пользователь u4 уже существует
Пользователь u5 уже существует
uid=1002(u1) gid=1002(u1) groups=1002(u1),100(users),1007(project)
uid=1003(u2) gid=1003(u2) groups=1003(u2),100(users),1007(project)
u1:x:1002:1002::/home/u1:/bin/bash
u2:x:1003:1003::/home/u2:/bin/bash
project:x:1007:u1,u2
```

С помощью `id` подтверждены идентификаторы пользователей и членство `u1`, `u2` в группе `project`. Записи `u1:x:...` и `project:x:...` получены из системных баз пользователей и групп.

### Обновление членства `u3`

**До повторного входа:**

```text
uid=1004(u3) gid=1004(u3) groups=1004(u3),100(users)
```

**После повторного входа:**

```text
uid=1004(u3) gid=1004(u3) groups=1004(u3),100(users),1007(project)
```

Изменение состава групп учитывается в новых пользовательских сессиях; уже запущенные процессы сохраняют прежний список дополнительных групп.

## Часть 3. Права доступа на файлы и каталоги

### Настроенные права

| Объект | Права | Владелец / группа | Назначение |
|---|---|---|---|
| `/DATA` | `drwxrwsr-x` | `root / project` | Общий каталог, SGID для наследования группы |
| `/DATA/sec1` | `drwxrwsrwt` | `root / project` | Общий каталог, sticky bit |
| `/DATA/sec2` | `drwxr-s---` | `u1 / sec2read` | Ограниченный доступ |
| `/DATA/sec3` | `drwxr-sr-x` | `root / project` | Каталог с демонстрационной программой |
| `/DATA/sec3/nano` | `-rwsr-xr-x` | `u1 / sec2read` | Демонстрация SUID |

**SGID** на `/DATA` позволяет новым объектам наследовать группу каталога. **Sticky bit** на `/DATA/sec1` ограничивает удаление чужих файлов. **SUID** на исполняемой копии `nano` обеспечивает выполнение с эффективными правами владельца `u1`.

### Проверки доступа

```text
touch: cannot touch '/DATA/test.txt': Permission denied
Hello
World
rm: cannot remove '/DATA/sec1/u3.txt': Operation not permitted
rm: cannot remove '/DATA/sec1/u1.txt': Operation not permitted
Secret Information
cat: /DATA/sec2/test.txt: Permission denied
-bash: line 1: /DATA/sec2/test.txt: Permission denied
Secret Information
Edited by u3
```

Отказы `Permission denied` и `Operation not permitted` показывают действие установленных ограничений. Строка `Edited by u3` отражает успешное редактирование с использованием SUID-копии редактора.

### Фактические права и обнаруженные SUID-файлы

```text
drwxrwsr-x 2 root project 4096 Nov 16 21:23 /DATA
-rw-rw-r-- 1 u1 project 12 Nov 16 21:26 /DATA/test.txt
drwxrwsrwt 2 root project 4096 Nov 16 21:29 /DATA/sec1
total 0
-rw-rw-r-- 1 u1 project 0 Nov 16 21:28 u1.txt
-rw-rw-r-- 1 u3 project 0 Nov 16 21:29 u3.txt
drwxr-s--- 2 u1 sec2read 4096 Nov 16 21:32 /DATA/sec2
total 4
-rw-r----- 1 u1 sec2read 19 Nov 16 21:32 test.txt
drwxr-sr-x 2 root project 4096 Nov 16 22:01 /DATA/sec3
total 300
-rwsr-xr-x 1 u1 sec2read 303960 Nov 16 22:01 nano
/usr/bin/newgrp
/usr/bin/umount
/usr/bin/su
/usr/bin/passwd
/usr/bin/sudo
/usr/bin/gpasswd
/usr/bin/fusermount3
/usr/bin/ntfs-3g
/usr/bin/chfn
/usr/bin/mount
/usr/bin/pkexec
/usr/bin/chsh
-rwsr-xr-x 1 root root 118168 Apr 19  2025 /usr/bin/passwd
```

Пример штатной SUID-программы - `/usr/bin/passwd`: изменение пароля возможно без предоставления обычному пользователю прямого доступа к `/etc/shadow`.

## Часть 4. SSH-аутентификация по ключам

Для `vboxuser` настроена авторизация с помощью SSH-ключей. Закрытый ключ остаётся на клиенте, открытый размещается на сервере в `~/.ssh/authorized_keys`.

### Итоговые параметры SSH

```text
port 22
logingracetime 30
maxauthtries 2
permitrootlogin no
pubkeyauthentication yes
passwordauthentication no
kbdinteractiveauthentication no
drwx------ 2 vboxuser vboxuser 4096 Nov 16 22:04 /home/vboxuser/.ssh
-rw------- 1 vboxuser vboxuser 103 Nov 16 22:04 /home/vboxuser/.ssh/authorized_keys
```

Прямой вход под `root` и вход по паролю отключены. Для каталога `.ssh` установлены права `700`, для файла `authorized_keys` - `600`.

### Проверка запрещённых подключений

![Отказ во входе по паролю и прямом SSH-подключении root](Отчёт_Практическая_3_Linux_материалы/ssh_denied.png)

*Рисунок 1. Проверка запрета парольной аутентификации `vboxuser` и прямого SSH-подключения `root`.*

Примеры команд для проверки конфигурации и подключений:

```bash
sshd -t
sshd -T | grep -E "^(permitrootlogin|passwordauthentication|pubkeyauthentication) "
```

```powershell
ssh -o PasswordAuthentication=no -p 2221 vboxuser@127.0.0.1
ssh -o PubkeyAuthentication=no -o PreferredAuthentications=password -p 2221 vboxuser@127.0.0.1
ssh -p 2221 root@127.0.0.1
```

Команда `sshd -t` проверяет синтаксис, а `sshd -T` показывает эффективные значения конфигурации SSH-сервера.

## Часть 5. Повышение привилегий, процессы и фоновые задания

### Ограничение `sudo` для `u1`

Содержимое файла `/etc/sudoers.d/u1`:

```text
u1 ALL=(root) /usr/bin/passwd u2, /usr/bin/passwd u3, /usr/bin/passwd u4, /usr/bin/passwd u5, /usr/bin/passwd vboxuser, /usr/bin/passwd ssz-1
```

Правило разрешает `u1` от имени `root` выполнять только перечисленные команды смены пароля. Проверка синтаксиса и запрещённых действий:

```text
/etc/sudoers: parsed OK
/etc/sudoers.d/README: parsed OK
/etc/sudoers.d/u1: parsed OK
Matching Defaults entries for u1 on debian-vm:
    env_reset, mail_badpass, secure_path=/usr/local/sbin\:/usr/local/bin\:/usr/sbin\:/usr/bin\:/sbin\:/bin, use_pty

User u1 may run the following commands on debian-vm:
    (root) /usr/bin/passwd u2, /usr/bin/passwd u3, /usr/bin/passwd u4, /usr/bin/passwd u5, /usr/bin/passwd vboxuser, /usr/bin/passwd
        ssz-1
Sorry, user u1 is not allowed to execute '/usr/bin/passwd root' as root on debian-vm.myguest.virtualbox.org.
Sorry, user u1 is not allowed to execute '/usr/bin/ls /root' as root on debian-vm.myguest.virtualbox.org.
Sorry, user u1 is not allowed to execute '/usr/bin/passwd u2 root' as root on debian-vm.myguest.virtualbox.org.
```

`visudo -c` подтвердил корректность конфигурации; вызовы `passwd root`, `ls /root` и `passwd u2 root` были отклонены.

### Сравнение `su`, `su -` и `sudo`

При `su` выполняется переключение пользователя; `su -` дополнительно создаёт login-окружение целевого пользователя. `sudo` запускает отдельную разрешённую команду с заданными полномочиями.

Из сохранённой проверки окружения:

```text
Обычный пользователь
/home/vboxuser
/home/vboxuser
SHELL=/bin/bash
PWD=/home/vboxuser
LOGNAME=vboxuser
HOME=/home/vboxuser
SSH_CONNECTION=10.0.2.2 44673 10.0.2.15 22
uid=0(root) gid=0(root) groups=0(root)
```

### Процессы и сигналы

С помощью `ps` и `pstree` наблюдалась цепочка процессов:

```text
systemd(1)---sshd(773)---sshd-session(5081)---sshd-session(5090)---bash(5091)---pstree(5431)
```

Команда `sleep 600` была остановлена сигналом `SIGSTOP`; в поле состояния `STAT` появилось значение `T`:

```text
5521    5443 T    sleep 600
```

| Сигнал | Назначение |
|---|---|
| `SIGTERM` (15) | Запрос корректного завершения |
| `SIGKILL` (9) | Принудительное завершение |
| `SIGSTOP` | Остановка выполнения |
| `SIGCONT` | Возобновление выполнения |
| `SIGHUP` | Сигнал разрыва терминальной связи; обычное действие - завершение |

### Фоновый скрипт `script32`

```bash
#!/bin/bash

while true; do
    echo "Время: $(date), PID: $$, PPID: $PPID" >> ~/script32.log
    sleep 2
done
```

Скрипт в бесконечном цикле раз в две секунды дописывает в `~/script32.log` время, собственный PID (`$$`) и PPID (`$PPID`).

### Проверка обычного запуска и `nohup`

```text
Обычный фоновый запуск
vboxuser    5694       1  0 22:46 ?        00:00:00 /bin/bash ./script32
vboxuser    5755    5633 33 22:47 pts/3    00:00:00 grep script32
Время: Mon Nov 16 10:47:09 PM MSK 2026, PID: 5694, PPID: 1
Время: Mon Nov 16 10:47:11 PM MSK 2026, PID: 5694, PPID: 1
Время: Mon Nov 16 10:47:13 PM MSK 2026, PID: 5694, PPID: 1
Время: Mon Nov 16 10:47:15 PM MSK 2026, PID: 5694, PPID: 1
Время: Mon Nov 16 10:47:17 PM MSK 2026, PID: 5694, PPID: 1
Запуск через nohup
vboxuser    5866       1  0 22:48 ?        00:00:00 /bin/bash ./script32
vboxuser    5942    5633 11 22:49 pts/3    00:00:00 grep script32
Время: Mon Nov 16 10:48:58 PM MSK 2026, PID: 5866, PPID: 1
Время: Mon Nov 16 10:49:00 PM MSK 2026, PID: 5866, PPID: 1
Время: Mon Nov 16 10:49:02 PM MSK 2026, PID: 5866, PPID: 1
Время: Mon Nov 16 10:49:04 PM MSK 2026, PID: 5866, PPID: 1
Время: Mon Nov 16 10:49:06 PM MSK 2026, PID: 5866, PPID: 1
   5866       1 vboxuser S    /bin/bash ./script32
   5993    5633 vboxuser S+   grep script32
```

В сохранённых наблюдениях **оба** процесса продолжили работу после завершения первоначальной SSH-сессии, а их PPID стал равен 1. Символ `&` запускает команду в фоне, а `nohup` настраивает игнорирование `SIGHUP`; обычный фоновый процесс не обязательно завершается при выходе из SSH.

### Мониторинг через `htop`

![Дерево процессов в htop](Отчёт_Практическая_3_Linux_материалы/htop.png)

*Рисунок 2. Мониторинг и дерево процессов в `htop`.*

## Часть 6. Аудит безопасности в `script_passport_v3.sh`

Скрипт инвентаризации дополнен функциями проверки привилегий и утилит, записи разделов, логирования, вывода справки, обработки ошибок и очистки временных файлов.

| Функция | Назначение |
|---|---|
| `check_privileges` | Проверка достаточности административных полномочий |
| `check_tool` | Проверка наличия необходимых утилит |
| `write_section` | Запись заголовка и содержимого раздела в отчёт |
| `log_run` | Запись даты запуска и версии `v3` в журнал |
| `usage` | Вывод справки |
| `die` | Сообщение об ошибке и ненулевое завершение |
| `cleanup` | Удаление временных `.tmp`-файлов |

### Результаты проверок

| Проверка | Результат |
|---|---|
| Запуск под `root` | Создан `PASSPORT/inventory.txt` с отметкой `Права запуска: root` |
| Запуск под `vboxuser` | Создан отчёт с отметкой `Права запуска: sudo` |
| Запуск под `u4` | Отказ, код завершения `1` |
| Повторные запуски | Пять записей о версии `v3` в `report.log` |
| Очистка | После проверок временных `.tmp`-файлов не найдено |

### Запуск без полномочий

```text
Ошибка: Пользователь не состоит в группе sudo
Код завершения: 1
```

### Новые разделы итогового отчёта

- **Пользователи и безопасность:** имя, UID, группы, последний вход, дата смены пароля.
- **Параметры sshd:** эффективные значения и источник конфигурации.
- **Топ-5 процессов по памяти:** PID, PPID, пользователь, `%MEM`, команда.
- **Подозрительные учётные записи:** пустые пароли и UID 0, отличный от `root`.
- **Файлы с SUID:** поиск в `/usr/bin` и `/usr/sbin`.

По результатам инвентаризации подозрительных учётных записей по указанным признакам не обнаружено. Полный текст скрипта и сгенерированный отчёт приведены в приложениях.

## Ответы на контрольные вопросы

### 1. Зачем при создании SSH-ключа задавать парольную фразу?

Парольная фраза защищает закрытый SSH-ключ на диске: если файл будет скопирован, для использования ключа потребуется знать эту фразу.

### 2. Зачем SSH показывает отпечаток ключа сервера?

Отпечаток позволяет проверить подлинность сервера. Если сохранённый ключ изменится, клиент предупредит о возможной подмене или переустановке сервера.

### 3. Можно ли определить одинаковые пароли по `/etc/shadow`?

Обычно нет: к паролям при хешировании применяются случайные соли, поэтому одинаковые пароли могут иметь разные хеши.

### 4. Права доступа к файлам и каталогам

| Атрибут | Обозначение | Для файла | Для каталога |
|---|---|---|---|
| Read | `r` | Чтение содержимого | Просмотр списка имён |
| Write | `w` | Изменение содержимого | Создание и удаление записей при наличии `x` |
| Execute | `x` | Запуск программы | Проход и доступ по известному имени |
| Set UID | SUID | Выполнение с эффективным UID владельца | Обычно не применяется |
| Set GID | SGID | Выполнение с эффективным GID группы | Наследование группы каталога |
| Sticky bit | `t` | Для обычных файлов практически не используется | Ограничение удаления чужих файлов |

### 5. Почему удаление файла зависит от прав каталога?

Удаление меняет запись в каталоге, поэтому обычно требуются `w+x` на содержащий файл каталог. Sticky bit ограничивает удаление чужих записей.

### 6. Как выдать права конкретному пользователю с помощью ACL?

```bash
setfacl -m u:u3:rwx file.txt
```

Для задачи с `sec2` можно выдать группе или конкретным пользователям доступ к каталогу и файлам через ACL без изменения владельца и основной группы.

### 7. Чем различаются `su`, `su -` и `sudo`?

`su` переключает пользователя, `su -` дополнительно создаёт полноценное login-окружение, а `sudo` выполняет разрешённую команду с заданными правами. Для повседневных задач `sudo` позволяет точнее ограничивать полномочия.

### 8. Удалось ли обойти ограничение `sudo`? Чем опасны шаблоны?

В сохранённых проверках запрещённые команды были отклонены. Широкие подстановочные шаблоны в `sudoers` могут разрешать непредусмотренные комбинации аргументов.

### 9. Чем SIGTERM отличается от SIGKILL?

`SIGTERM` можно обработать или проигнорировать. `SIGKILL` нельзя перехватить, заблокировать или проигнорировать.

### 10. Что происходит с фоновым процессом при закрытии SSH? Зачем `nohup`?

`&` запускает команду в фоне, но не обеспечивает игнорирование `SIGHUP`. `nohup` позволяет игнорировать этот сигнал. В сохранённом опыте оба варианта остались работать, а после завершения родительской оболочки получили PPID 1.

### 11. Что такое зомби-процесс?

Зомби уже завершил выполнение, но его запись остаётся до получения родителем статуса завершения. `kill -9` не может завершить его повторно.

### 12. Чем `sshd -T` отличается от `grep` по конфигурационному файлу?

`sshd -T` выводит итоговую конфигурацию с учётом применяемых настроек и значений по умолчанию. `grep` показывает лишь найденные строки текстового файла. Например, `port 22` может быть показан `sshd -T`, хотя в конфигурации явно не задан.

### 13. Чем опасен SUID-root?

Если в программе с SUID и владельцем `root` обнаружится уязвимость, она может дать непривилегированному пользователю возможность выполнять действия с повышенными правами.

---

## Приложение 1. Скрипт `script31`

```bash
#!/bin/bash
if [ "$#" -ne 2 ]; then
	echo "Нужно передать 2 аргумента"
	exit 1
fi
if [ "$EUID" -ne 0 ]; then
	echo "Скрипт должен запускаться от root"
	exit 1
fi
count=$1
start=$2
end=$((start+count-1))
for i in $(seq "$start" "$end"); do
	if [ -z "$(getent passwd u$i)" ]; then
		adduser --disabled-password --gecos "" "u$i"
		echo "u$i:DerParol$i" | chpasswd
		echo "Пользователь u$i создаг"
	else
		echo "Пользователь u$i уже существует"
	fi
done
```

## Приложение 2. Скрипт `script32`

```bash
#!/bin/bash

while true; do
    echo "Время: $(date), PID: $$, PPID: $PPID" >> ~/script32.log
    sleep 2
done
```

## Приложение 3. Исходный код `script_passport_v3.sh`

```bash
#!/bin/bash
usage() {
echo "Использование: $0 [-h] [файл_отчета]"
}
die() {
echo "Ошибка: $1" >&2
exit 1
}
check_privileges() {
if [ "$EUID" -eq 0 ]; then
priv=""
access="root"
else
if [ -z "$(which sudo)" ]; then
die "Нужны права root или sudo"
fi
if [ -z "$(id -nG | grep -w sudo)" ]; then
die "Пользователь не состоит в группе sudo"
fi
sudo -v
if [ "$?" -ne 0 ]; then
die "Нет доступа к sudo"
fi
priv="sudo"
access="sudo"
fi
}
check_tool() {
if [ -z "$(which "$1")" ]; then
if [ ! -x "/usr/sbin/$1" ]; then
die "Не найдена команда $1. Установите пакет $2"
fi
fi
}
write_section() {
echo "========$1========" >> "$REPORT"
cat "$2" >> "$REPORT"
}
log_run() {
echo "Скрипт v3 запущен: $(date). Отчет: $REPORT" >> PASSPORT/log/report.log
}
cleanup() {
find PASSPORT -type f -name "*.tmp" -delete
}
if [ "$1" = "-h" ]; then
usage
exit 0
fi
if [ "$#" -gt 1 ]; then
usage
exit 1
fi
REPORT="${1:-PASSPORT/inventory.txt}"
check_privileges
check_tool lscpu util-linux
check_tool dmidecode dmidecode
check_tool lspci pciutils
check_tool chage passwd
check_tool sshd openssh-server
check_tool ps procps
mkdir -p PASSPORT/tmp PASSPORT/log
trap cleanup EXIT
trap 'exit 1' INT TERM
hostname > PASSPORT/tmp/host.tmp
date >> PASSPORT/tmp/host.tmp
whoami > PASSPORT/tmp/users.tmp
who >> PASSPORT/tmp/users.tmp
pwd > PASSPORT/tmp/directory.tmp
ls >> PASSPORT/tmp/directory.tmp
uname -s > PASSPORT/tmp/kernel.tmp
uname -r >> PASSPORT/tmp/kernel.tmp
uname -m >> PASSPORT/tmp/kernel.tmp
lscpu > PASSPORT/tmp/cpu.tmp
$priv /usr/sbin/dmidecode -t baseboard > PASSPORT/tmp/board.tmp
$priv /usr/sbin/dmidecode -t bios > PASSPORT/tmp/bios.tmp
lspci > PASSPORT/tmp/pci.tmp
cat /proc/meminfo > PASSPORT/tmp/memory.tmp
cat /proc/cpuinfo > PASSPORT/tmp/cpuinfo.tmp
cat /etc/os-release > PASSPORT/tmp/os.tmp
getent passwd | awk -F: '$3 == 0 || ($3 >= 1000 && $3 < 60000) {print $1}' > PASSPORT/tmp/usernames.tmp
echo "" > PASSPORT/tmp/security_users.tmp
for user in $(cat PASSPORT/tmp/usernames.tmp); do
echo "Пользователь: $user" >> PASSPORT/tmp/security_users.tmp
echo "UID: $(id -u "$user")" >> PASSPORT/tmp/security_users.tmp
echo "Группы: $(id -nG "$user")" >> PASSPORT/tmp/security_users.tmp
if [ -z "$(which lastlog2)" ]; then
echo "Последний вход: нет данных" >> PASSPORT/tmp/security_users.tmp
else
login=$($priv lastlog2 -u "$user" 2>/dev/null | tail -n +2)
if [ -z "$login" ]; then
echo "Последний вход: нет данных" >> PASSPORT/tmp/security_users.tmp
else
echo "Последний вход: $login" >> PASSPORT/tmp/security_users.tmp
fi
fi
change=$($priv env LC_ALL=C chage -l "$user" 2>/dev/null | grep "Last password change")
if [ -z "$change" ]; then
echo "Последняя смена пароля: нет данных" >> PASSPORT/tmp/security_users.tmp
else
echo "$change" >> PASSPORT/tmp/security_users.tmp
fi
done
$priv /usr/sbin/sshd -T | grep -E '^(permitrootlogin|port|logingracetime|maxauthtries|passwordauthentication|pubkeyauthentication) ' > PASSPORT/tmp/ssh.tmp
echo "Параметры из конфигурационных файлов:" >> PASSPORT/tmp/ssh.tmp
grep -iE '^[[:space:]]*(PermitRootLogin|Port|LoginGraceTime|MaxAuthTries|PasswordAuthentication|PubkeyAuthentication)[[:space:]]' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf >> PASSPORT/tmp/ssh.tmp 2>/dev/null
echo "Источник параметров:" >> PASSPORT/tmp/ssh.tmp
for parameter in permitrootlogin port logingracetime maxauthtries passwordauthentication pubkeyauthentication; do
found=$(grep -ihE "^[[:space:]]*$parameter[[:space:]]" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null)
if [ -z "$found" ]; then
echo "$parameter: явно не задан" >> PASSPORT/tmp/ssh.tmp
else
echo "$parameter: указан в конфигурации" >> PASSPORT/tmp/ssh.tmp
fi
done
ps -eo pid,ppid,user,%mem,cmd --sort=-%mem | head -n 6 > PASSPORT/tmp/processes.tmp
echo "Пользователи с пустыми паролями:" > PASSPORT/tmp/suspicious.tmp
empty=$($priv cat /etc/shadow | awk -F: '$2 == "" {print $1}')
if [ -z "$empty" ]; then
echo "Не обнаружены" >> PASSPORT/tmp/suspicious.tmp
else
echo "$empty" >> PASSPORT/tmp/suspicious.tmp
fi
echo "Пользователи с UID 0, кроме root:" >> PASSPORT/tmp/suspicious.tmp
zero=$(getent passwd | awk -F: '$3 == 0 && $1 != "root" {print $1}')
if [ -z "$zero" ]; then
echo "Не обнаружены" >> PASSPORT/tmp/suspicious.tmp
else
echo "$zero" >> PASSPORT/tmp/suspicious.tmp
fi
find /usr/bin /usr/sbin -type f -perm -4000 > PASSPORT/tmp/suid.tmp
echo "Версия отчета: v3" > "$REPORT"
if [ "$?" -ne 0 ]; then
die "Не удалось создать файл отчета"
fi
echo "Скрипт запущен пользователем: $(whoami)" >> "$REPORT"
echo "Права запуска: $access" >> "$REPORT"
write_section "Информация о хосте" PASSPORT/tmp/host.tmp
write_section "Информация о пользователях" PASSPORT/tmp/users.tmp
write_section "Информация о директории" PASSPORT/tmp/directory.tmp
write_section "Информация о ядре" PASSPORT/tmp/kernel.tmp
write_section "Информация об операционной системе" PASSPORT/tmp/os.tmp
write_section "Информация о процессоре" PASSPORT/tmp/cpu.tmp
echo "========Частота процессора========" >> "$REPORT"
grep "cpu MHz" PASSPORT/tmp/cpuinfo.tmp >> "$REPORT"
write_section "Информация об оперативной памяти" PASSPORT/tmp/memory.tmp
write_section "Информация о материнской плате" PASSPORT/tmp/board.tmp
write_section "Информация о BIOS" PASSPORT/tmp/bios.tmp
write_section "Информация о PCI устройствах" PASSPORT/tmp/pci.tmp
write_section "Пользователи и безопасность" PASSPORT/tmp/security_users.tmp
write_section "Параметры sshd" PASSPORT/tmp/ssh.tmp
write_section "Топ-5 процессов по памяти" PASSPORT/tmp/processes.tmp
write_section "Подозрительные учетные записи" PASSPORT/tmp/suspicious.tmp
write_section "Файлы с suid" PASSPORT/tmp/suid.tmp
log_run
echo "Отчет создан: $REPORT"
```

## Приложение 4. Отчёт `PASSPORT/inventory.txt`

Полный вывод скрипта на момент запуска 16.11.2026. Состояние SSH в этом выводе относится к первоначальному этапу работы; итоговые настройки SSH представлены в части 4.

```text
Версия отчета: v3
Скрипт запущен пользователем: root
Права запуска: root
========Информация о хосте========
debian-vm
Mon Nov 16 11:39:44 PM MSK 2026
========Информация о пользователях========
root
vboxuser sshd pts/3   2026-11-16 22:46 (10.0.2.2)
vboxuser seat0        2026-11-16 19:45
vboxuser tty2         2026-11-16 19:45
root     pts/0        2026-11-16 21:23
u3       seat0        2026-11-16 21:14
u3       tty3         2026-11-16 21:14
root     sshd pts/1   2026-11-16 19:46 (10.0.2.2)
========Информация о директории========
/root/lab3
my_inventory.txt
PASSPORT
script31
script_passport_v3.sh
ssh_before_keys.conf
========Информация о ядре========
Linux
6.12.113+deb13-amd64
x86_64
========Информация об операционной системе========
PRETTY_NAME="Debian GNU/Linux 13 (trixie)"
NAME="Debian GNU/Linux"
VERSION_ID="13"
VERSION="13 (trixie)"
VERSION_CODENAME=trixie
DEBIAN_VERSION_FULL=13.7
ID=debian
HOME_URL="https://www.debian.org/"
SUPPORT_URL="https://www.debian.org/support"
BUG_REPORT_URL="https://bugs.debian.org/"
========Информация о процессоре========
Architecture:                            x86_64
CPU op-mode(s):                          32-bit, 64-bit
Address sizes:                           39 bits physical, 48 bits virtual
Byte Order:                              Little Endian
CPU(s):                                  1
On-line CPU(s) list:                     0
Vendor ID:                               GenuineIntel
Model name:                              13th Gen Intel(R) Core(TM) i5-13420H
CPU family:                              6
Model:                                   186
Thread(s) per core:                      1
Core(s) per socket:                      1
Socket(s):                               1
Stepping:                                2
BogoMIPS:                                5222.42
Flags:                                   fpu vme de pse tsc msr pae mce cx8 apic sep mtrr pge mca cmov pat pse36 clflush mmx fxsr sse sse2 ht syscall nx rdtscp lm constant_tsc rep_good nopl xtopology nonstop_tsc cpuid tsc_known_freq pni pclmulqdq ssse3 fma cx16 pcid sse4_1 sse4_2 movbe popcnt aes xsave avx f16c rdrand hypervisor lahf_lm abm 3dnowprefetch ibrs_enhanced fsgsbase bmi1 avx2 bmi2 invpcid rdseed adx clflushopt sha_ni arat md_clear flush_l1d arch_capabilities
Hypervisor vendor:                       KVM
Virtualization type:                     full
L1d cache:                               48 KiB (1 instance)
L1i cache:                               32 KiB (1 instance)
L2 cache:                                1.3 MiB (1 instance)
L3 cache:                                12 MiB (1 instance)
NUMA node(s):                            1
NUMA node0 CPU(s):                       0
Vulnerability Gather data sampling:      Not affected
Vulnerability Indirect target selection: Mitigation; Aligned branch/return thunks
Vulnerability Itlb multihit:             Not affected
Vulnerability L1tf:                      Not affected
Vulnerability Mds:                       Not affected
Vulnerability Meltdown:                  Not affected
Vulnerability Mmio stale data:           Not affected
Vulnerability Reg file data sampling:    Vulnerable: No microcode
Vulnerability Retbleed:                  Mitigation; Enhanced IBRS
Vulnerability Spec rstack overflow:      Not affected
Vulnerability Spec store bypass:         Vulnerable
Vulnerability Spectre v1:                Mitigation; usercopy/swapgs barriers and __user pointer sanitization
Vulnerability Spectre v2:                Mitigation; Enhanced / Automatic IBRS; PBRSB-eIBRS SW sequence; BHI SW loop, KVM SW loop
Vulnerability Srbds:                     Not affected
Vulnerability Tsa:                       Not affected
Vulnerability Tsx async abort:           Not affected
Vulnerability Vmscape:                   Not affected
========Частота процессора========
cpu MHz		: 2611.212
========Информация об оперативной памяти========
MemTotal:        2021304 kB
MemFree:          323384 kB
MemAvailable:     959568 kB
Buffers:           31504 kB
Cached:           720084 kB
SwapCached:            0 kB
Active:           665544 kB
Inactive:         783384 kB
Active(anon):     394136 kB
Inactive(anon):   315816 kB
Active(file):     271408 kB
Inactive(file):   467568 kB
Unevictable:        5820 kB
Mlocked:            5820 kB
SwapTotal:       1127420 kB
SwapFree:        1127152 kB
Zswap:                 0 kB
Zswapped:              0 kB
Dirty:                48 kB
Writeback:             0 kB
AnonPages:        694776 kB
Mapped:           287460 kB
Shmem:              7580 kB
KReclaimable:      57524 kB
Slab:             130592 kB
SReclaimable:      57524 kB
SUnreclaim:        73068 kB
KernelStack:        8376 kB
PageTables:        17328 kB
SecPageTables:         0 kB
NFS_Unstable:          0 kB
Bounce:                0 kB
WritebackTmp:          0 kB
CommitLimit:     2138072 kB
Committed_AS:    4303100 kB
VmallocTotal:   34359738367 kB
VmallocUsed:       29732 kB
VmallocChunk:          0 kB
Percpu:              776 kB
HardwareCorrupted:     0 kB
AnonHugePages:    360448 kB
ShmemHugePages:        0 kB
ShmemPmdMapped:        0 kB
FileHugePages:         0 kB
FilePmdMapped:         0 kB
Unaccepted:            0 kB
HugePages_Total:       0
HugePages_Free:        0
HugePages_Rsvd:        0
HugePages_Surp:        0
Hugepagesize:       2048 kB
Hugetlb:               0 kB
DirectMap4k:      128960 kB
DirectMap2M:     1968128 kB
========Информация о материнской плате========
# dmidecode 3.6
Getting SMBIOS data from sysfs.
SMBIOS 2.5 present.

Handle 0x0008, DMI type 2, 15 bytes
Base Board Information
	Manufacturer: Oracle Corporation
	Product Name: VirtualBox
	Version: 1.2
	Serial Number: 0
	Asset Tag: Not Specified
	Features:
		Board is a hosting board
	Location In Chassis: Not Specified
	Chassis Handle: 0x0003
	Type: Motherboard
	Contained Object Handles: 0

========Информация о BIOS========
# dmidecode 3.6
Getting SMBIOS data from sysfs.
SMBIOS 2.5 present.

Handle 0x0000, DMI type 0, 24 bytes
BIOS Information
	Vendor: innotek GmbH
	Version: VirtualBox
	Release Date: 12/01/2006
	Address: 0xE0000
	Runtime Size: 128 kB
	ROM Size: 128 kB
	Characteristics:
		ISA is supported
		PCI is supported
		Boot from CD is supported
		Selectable boot is supported
		8042 keyboard services are supported (int 9h)
		CGA/mono video services are supported (int 10h)
		ACPI is supported
		Targeted content distribution is supported
	BIOS Revision: 0.1
	Firmware Revision: 0.1

========Информация о PCI устройствах========
00:00.0 Host bridge: Intel Corporation 440FX - 82441FX PMC [Natoma] (rev 02)
00:01.0 ISA bridge: Intel Corporation 82371SB PIIX3 ISA [Natoma/Triton II]
00:01.1 IDE interface: Intel Corporation 82371AB/EB/MB PIIX4 IDE (rev 01)
00:02.0 VGA compatible controller: VMware SVGA II Adapter
00:03.0 Ethernet controller: Intel Corporation 82540EM Gigabit Ethernet Controller (rev 02)
00:04.0 System peripheral: InnoTek Systemberatung GmbH VirtualBox Guest Service
00:05.0 Multimedia audio controller: Intel Corporation 82801AA AC'97 Audio Controller (rev 01)
00:06.0 USB controller: Apple Inc. KeyLargo/Intrepid USB
00:07.0 Bridge: Intel Corporation 82371AB/EB/MB PIIX4 ACPI (rev 08)
00:0b.0 USB controller: Intel Corporation 82801FB/FBM/FR/FW/FRW (ICH6 Family) USB2 EHCI Controller
00:0d.0 SATA controller: Intel Corporation 82801HM/HEM (ICH8M/ICH8M-E) SATA Controller [AHCI mode] (rev 02)
========Пользователи и безопасность========

Пользователь: root
UID: 0
Группы: root
Последний вход: root             pts/1    10.0.2.2                                   Mon Nov 16 19:46:42 +0300 2026
Last password change					: Oct 08, 2026
Пользователь: vboxuser
UID: 1000
Группы: vboxuser sudo users
Последний вход: vboxuser         pts/2    10.0.2.2                                   Mon Nov 16 22:48:25 +0300 2026
Last password change					: Oct 08, 2026
Пользователь: ssz-1
UID: 1001
Группы: ssz-1 users
Последний вход: ssz-1            pts/2    10.0.2.2                                   Mon Nov 16 20:02:20 +0300 2026
Last password change					: Nov 16, 2026
Пользователь: u1
UID: 1002
Группы: u1 users project
Последний вход: u1                                                                   **Never logged in**
Last password change					: Nov 16, 2026
Пользователь: u2
UID: 1003
Группы: u2 users project
Последний вход: u2                                                                   **Never logged in**
Last password change					: Nov 16, 2026
Пользователь: u3
UID: 1004
Группы: u3 users project
Последний вход: u3                                                                   **Never logged in**
Last password change					: Nov 16, 2026
Пользователь: u4
UID: 1005
Группы: u4 users sec2read
Последний вход: u4               pts/1                                               Mon Nov 16 23:39:12 +0300 2026
Last password change					: Nov 16, 2026
Пользователь: u5
UID: 1006
Группы: u5 users sec2read
Последний вход: u5                                                                   **Never logged in**
Last password change					: Nov 16, 2026
========Параметры sshd========
port 22
logingracetime 30
maxauthtries 2
permitrootlogin yes
pubkeyauthentication yes
passwordauthentication yes
Параметры из конфигурационных файлов:
/etc/ssh/sshd_config.d/00-lab3.conf:PermitRootLogin yes
/etc/ssh/sshd_config.d/00-lab3.conf:PasswordAuthentication yes
/etc/ssh/sshd_config.d/00-lab3.conf:MaxAuthTries 2
/etc/ssh/sshd_config.d/00-lab3.conf:LoginGraceTime 30
Источник параметров:
permitrootlogin: указан в конфигурации
port: явно не задан
logingracetime: указан в конфигурации
maxauthtries: указан в конфигурации
passwordauthentication: указан в конфигурации
pubkeyauthentication: явно не задан
========Топ-5 процессов по памяти========
    PID    PPID USER     %MEM CMD
   1490    1321 vboxuser 14.5 /usr/bin/gnome-shell
   1597    1456 vboxuser 11.0 /usr/bin/gnome-software --gapplication-service
   1951    1490 vboxuser  6.0 /usr/libexec/mutter-x11-frames
   1575    1456 vboxuser  3.8 /usr/libexec/evolution-data-server/evolution-alarm-notify
   1915    1321 vboxuser  3.5 /usr/libexec/gsd-xsettings
========Подозрительные учетные записи========
Пользователи с пустыми паролями:
Не обнаружены
Пользователи с UID 0, кроме root:
Не обнаружены
========Файлы с suid========
/usr/bin/newgrp
/usr/bin/umount
/usr/bin/su
/usr/bin/passwd
/usr/bin/sudo
/usr/bin/gpasswd
/usr/bin/fusermount3
/usr/bin/ntfs-3g
/usr/bin/chfn
/usr/bin/mount
/usr/bin/pkexec
/usr/bin/chsh
/usr/sbin/pppd
```

## Приложение 5. Журнал `PASSPORT/log/report.log`

```text
Скрипт v3 запущен: Mon Nov 16 11:36:23 PM MSK 2026. Отчет: PASSPORT/inventory.txt
Скрипт v3 запущен: Mon Nov 16 11:37:45 PM MSK 2026. Отчет: /root/lab3/my_inventory.txt
Скрипт v3 запущен: Mon Nov 16 11:37:58 PM MSK 2026. Отчет: PASSPORT/inventory.txt
Скрипт v3 запущен: Mon Nov 16 11:38:00 PM MSK 2026. Отчет: PASSPORT/inventory.txt
Скрипт v3 запущен: Mon Nov 16 11:39:44 PM MSK 2026. Отчет: PASSPORT/inventory.txt
```

