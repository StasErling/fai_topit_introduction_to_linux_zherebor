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
        if ! command -v sudo >/dev/null; then
            die "Нужны права root или sudo"
        fi
        if ! id -nG | grep -qw sudo; then
            die "Пользователь не состоит в группе sudo"
        fi
        if ! sudo -v; then
            die "Нет доступа к sudo"
        fi
        priv="sudo"
        access="sudo"
    fi
}

check_tool() {
    if ! command -v "$1" >/dev/null; then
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
    echo "Скрипт v5 запущен: $(date). Отчет: $REPORT" >> PASSPORT/log/report.log
}

cleanup() {
    if [ -d "$TMP_DIR" ]; then
        find "$TMP_DIR" -maxdepth 1 -type f -name "*.tmp" -delete
        rmdir "$TMP_DIR"
    fi
}


# Отсутствующее значение в отчёте обозначаем прочерком.
field() {
    if [ -z "$1" ]; then
        echo "—"
    else
        echo "$1"
    fi
}

collect_lvm() {
    for tool in pvs vgs lvs; do
        if ! command -v "$tool" >/dev/null; then
            echo "LVM не используется"
            return
        fi
    done

    $priv pvs --noheadings --separator ' | ' -o pv_name,pv_uuid,vg_name,pv_size,pv_free > "$TMP_DIR/pv.tmp"
    $priv vgs --noheadings --separator ' | ' -o vg_name,pv_count,lv_count,vg_size,vg_free > "$TMP_DIR/vg.tmp"
    $priv lvs -a --segments --noheadings --separator ' | ' -o vg_name,lv_name,lv_size,segtype,devices > "$TMP_DIR/lv.tmp"

    if [ ! -s "$TMP_DIR/pv.tmp" ] && [ ! -s "$TMP_DIR/vg.tmp" ] && [ ! -s "$TMP_DIR/lv.tmp" ]; then
        echo "LVM не используется"
        return
    fi

    echo "PV | UUID | VG | Размер | Свободно"
    cat "$TMP_DIR/pv.tmp"
    echo "VG | Количество PV | Количество LV | Размер | Свободно"
    cat "$TMP_DIR/vg.tmp"
    echo "VG | LV | Размер | Тип отображения | Устройства"
    cat "$TMP_DIR/lv.tmp"
}

collect_mounts() {
    echo "Источник | Точка монтирования | Тип | Опции"
    findmnt -rn -o SOURCE,TARGET,FSTYPE,OPTIONS | grep '^/dev/'

    echo "Проверка записей /etc/fstab:"
    findmnt --fstab --evaluate -rn -o SOURCE,TARGET,FSTYPE > "$TMP_DIR/fstab.tmp"
    while read -r source target type; do
        if [ "$type" = "swap" ]; then
            continue
        fi
        # findmnt в режиме -r кодирует пробелы в путях как \x20.
        source=$(printf '%b' "$source")
        target=$(printf '%b' "$target")
        if findmnt -rn --source "$source" --mountpoint "$target" >/dev/null; then
            echo "$source -> $target: смонтировано"
        else
            echo "$source -> $target: НЕ СМОНТИРОВАНО"
        fi
    done < "$TMP_DIR/fstab.tmp"
}

collect_storage() {
    local LC_ALL=C
    export LC_ALL

    echo "Диск | Размер | Сектор (байт) | Секторы по 512 байт | Модель" > "$TMP_DIR/disks.tmp"
    echo "Раздел | Родительский диск | Размер | Таблица разделов | PARTUUID" > "$TMP_DIR/partitions.tmp"
    echo "Устройство | Тип | UUID | Метка | Размер устройства | Размер ФС | Занято | Использовано" > "$TMP_DIR/filesystems.tmp"

    # Для каждого устройства обрабатываем одну строку. Исключаем loop.
    lsblk -lpn -e7 -o NAME,TYPE | sort -u > "$TMP_DIR/devices.tmp"
    while read -r dev kind; do
        size=$(lsblk -dn -o SIZE "$dev")

        if [ "$kind" = "disk" ]; then
            sector=$($priv blockdev --getss "$dev")
            count=$($priv blockdev --getsz "$dev")
            model=$(lsblk -dn -o MODEL "$dev")
            echo "$dev | $size | $sector | $count | $(field "$model")" >> "$TMP_DIR/disks.tmp"
        fi

        if [ "$kind" = "part" ]; then
            parent=$(lsblk -dnp -o PKNAME "$dev")
            table=$(lsblk -dn -o PTTYPE "$dev")
            partuuid=$(lsblk -dn -o PARTUUID "$dev")
            echo "$dev | $(field "$parent") | $size | $(field "$table") | $(field "$partuuid")" >> "$TMP_DIR/partitions.tmp"
        fi

        # У пустых дисков и разделов тоже должна быть строка.
        type=$(lsblk -dn -o FSTYPE "$dev")
        if [ -z "$type" ] && [ "$kind" != "disk" ] && [ "$kind" != "part" ]; then
            continue
        fi
        uuid=$(lsblk -dn -o UUID "$dev")
        label=$(lsblk -dn -o LABEL "$dev")
        total=$(lsblk -dn -o FSSIZE "$dev")
        used=$(lsblk -dn -o FSUSED "$dev")
        percent=$(lsblk -dn -o FSUSE% "$dev")
        info="$dev | $(field "$type") | $(field "$uuid") | $(field "$label") | $size"
        echo "$info | $(field "$total") | $(field "$used") | $(field "$percent")" >> "$TMP_DIR/filesystems.tmp"
    done < "$TMP_DIR/devices.tmp"

    collect_mounts > "$TMP_DIR/mountpoints.tmp"
    collect_lvm > "$TMP_DIR/lvm.tmp"
}

collect_docker() {
    if ! command -v docker >/dev/null; then
        echo "Docker не установлен"
        return
    fi

    if ! systemctl is-active --quiet docker; then
        echo "Docker установлен, служба не запущена"
        return
    fi

    $priv docker version --format 'Клиент {{.Client.Version}}, сервер {{.Server.Version}}'
    echo "Репозиторий | Тег | ID | Размер"
    $priv docker images --format '{{.Repository}} | {{.Tag}} | {{.ID}} | {{.Size}}'

    if ! $priv docker ps --format '{{.ID}} | {{.Names}} | {{.Image}} | {{.Status}} | {{.Ports}}' > "$TMP_DIR/containers.tmp"; then
        echo "Ошибка получения списка контейнеров"
    elif [ -s "$TMP_DIR/containers.tmp" ]; then
        echo "ID | Имя | Образ | Статус | Порты"
        cat "$TMP_DIR/containers.tmp"
    else
        echo "Запущенных контейнеров нет"
    fi
}

if [ "$1" = "-h" ]; then
    usage
    exit 0
fi
if [ "$#" -gt 1 ]; then
    usage
    exit 1
fi
REPORT="PASSPORT/inventory.txt"
if [ -n "$1" ]; then
    REPORT="$1"
fi
check_privileges
# В Debian утилиты LVM находятся в /usr/sbin.
export PATH="/usr/sbin:/sbin:$PATH"
check_tool lscpu util-linux
check_tool dmidecode dmidecode
check_tool lspci pciutils
check_tool chage passwd
check_tool sshd openssh-server
check_tool ps procps
check_tool lsblk util-linux
check_tool blockdev util-linux
check_tool findmnt util-linux

# Временные файлы одного запуска хранятся в отдельном каталоге.
mkdir -p PASSPORT/tmp PASSPORT/log || die "Не удалось создать каталоги"
TMP_DIR=$(mktemp -d PASSPORT/tmp/run.XXXXXX) || die "Не удалось создать временный каталог"
trap cleanup EXIT
trap 'exit 1' INT TERM

# Сбор информации о системе.
hostname > "$TMP_DIR/host.tmp"
date >> "$TMP_DIR/host.tmp"
whoami > "$TMP_DIR/users.tmp"
who >> "$TMP_DIR/users.tmp"
pwd > "$TMP_DIR/directory.tmp"
ls >> "$TMP_DIR/directory.tmp"
uname -s > "$TMP_DIR/kernel.tmp"
uname -r >> "$TMP_DIR/kernel.tmp"
uname -m >> "$TMP_DIR/kernel.tmp"
lscpu > "$TMP_DIR/cpu.tmp"
$priv /usr/sbin/dmidecode -t baseboard > "$TMP_DIR/board.tmp"
$priv /usr/sbin/dmidecode -t bios > "$TMP_DIR/bios.tmp"
lspci > "$TMP_DIR/pci.tmp"
cat /proc/meminfo > "$TMP_DIR/memory.tmp"
cat /proc/cpuinfo > "$TMP_DIR/cpuinfo.tmp"
cat /etc/os-release > "$TMP_DIR/os.tmp"

# Пользователи и безопасность.
getent passwd | awk -F: '$3 == 0 || ($3 >= 1000 && $3 < 60000) {print $1}' > "$TMP_DIR/usernames.tmp"
echo "" > "$TMP_DIR/security_users.tmp"
while read -r user; do
    echo "Пользователь: $user" >> "$TMP_DIR/security_users.tmp"
    echo "UID: $(id -u "$user")" >> "$TMP_DIR/security_users.tmp"
    echo "Группы: $(id -nG "$user")" >> "$TMP_DIR/security_users.tmp"
    if ! command -v lastlog2 >/dev/null; then
        echo "Последний вход: нет данных" >> "$TMP_DIR/security_users.tmp"
    else
        login=$($priv lastlog2 -u "$user" 2>/dev/null | tail -n +2)
        if [ -z "$login" ]; then
            echo "Последний вход: нет данных" >> "$TMP_DIR/security_users.tmp"
        else
            echo "Последний вход: $login" >> "$TMP_DIR/security_users.tmp"
        fi
    fi
    change=$($priv env LC_ALL=C chage -l "$user" 2>/dev/null | grep "Last password change")
    if [ -z "$change" ]; then
        echo "Последняя смена пароля: нет данных" >> "$TMP_DIR/security_users.tmp"
    else
        echo "$change" >> "$TMP_DIR/security_users.tmp"
    fi
done < "$TMP_DIR/usernames.tmp"
$priv /usr/sbin/sshd -T | grep -E '^(permitrootlogin|port|logingracetime|maxauthtries|passwordauthentication|pubkeyauthentication) ' > "$TMP_DIR/ssh.tmp"
echo "Параметры из конфигурационных файлов:" >> "$TMP_DIR/ssh.tmp"
grep -iE '^[[:space:]]*(PermitRootLogin|Port|LoginGraceTime|MaxAuthTries|PasswordAuthentication|PubkeyAuthentication)[[:space:]]' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf >> "$TMP_DIR/ssh.tmp" 2>/dev/null
echo "Источник параметров:" >> "$TMP_DIR/ssh.tmp"
for parameter in permitrootlogin port logingracetime maxauthtries passwordauthentication pubkeyauthentication; do
    found=$(grep -ihE "^[[:space:]]*$parameter[[:space:]]" /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null)
    if [ -z "$found" ]; then
        echo "$parameter: явно не задан" >> "$TMP_DIR/ssh.tmp"
    else
        echo "$parameter: указан в конфигурации" >> "$TMP_DIR/ssh.tmp"
    fi
done
ps -eo pid,ppid,user,%mem,cmd --sort=-%mem | head -n 6 > "$TMP_DIR/processes.tmp"
echo "Пользователи с пустыми паролями:" > "$TMP_DIR/suspicious.tmp"
empty=$($priv cat /etc/shadow | awk -F: '$2 == "" {print $1}')
if [ -z "$empty" ]; then
    echo "Не обнаружены" >> "$TMP_DIR/suspicious.tmp"
else
    echo "$empty" >> "$TMP_DIR/suspicious.tmp"
fi
echo "Пользователи с UID 0, кроме root:" >> "$TMP_DIR/suspicious.tmp"
zero=$(getent passwd | awk -F: '$3 == 0 && $1 != "root" {print $1}')
if [ -z "$zero" ]; then
    echo "Не обнаружены" >> "$TMP_DIR/suspicious.tmp"
else
    echo "$zero" >> "$TMP_DIR/suspicious.tmp"
fi
find /usr/bin /usr/sbin -type f -perm -4000 > "$TMP_DIR/suid.tmp"
collect_storage
collect_docker > "$TMP_DIR/docker.tmp"

# Формирование отчёта.
echo "Версия отчета: v5" > "$REPORT"
if [ "$?" -ne 0 ]; then
    die "Не удалось создать файл отчета"
fi
echo "Скрипт запущен пользователем: $(whoami)" >> "$REPORT"
echo "Права запуска: $access" >> "$REPORT"
write_section "Информация о хосте" "$TMP_DIR/host.tmp"
write_section "Информация о пользователях" "$TMP_DIR/users.tmp"
write_section "Информация о директории" "$TMP_DIR/directory.tmp"
write_section "Информация о ядре" "$TMP_DIR/kernel.tmp"
write_section "Информация об операционной системе" "$TMP_DIR/os.tmp"
write_section "Информация о процессоре" "$TMP_DIR/cpu.tmp"
echo "========Частота процессора========" >> "$REPORT"
grep "cpu MHz" "$TMP_DIR/cpuinfo.tmp" >> "$REPORT"
write_section "Информация об оперативной памяти" "$TMP_DIR/memory.tmp"
write_section "Информация о материнской плате" "$TMP_DIR/board.tmp"
write_section "Информация о BIOS" "$TMP_DIR/bios.tmp"
write_section "Информация о PCI устройствах" "$TMP_DIR/pci.tmp"
write_section "Пользователи и безопасность" "$TMP_DIR/security_users.tmp"
write_section "Параметры sshd" "$TMP_DIR/ssh.tmp"
write_section "Топ-5 процессов по памяти" "$TMP_DIR/processes.tmp"
write_section "Подозрительные учетные записи" "$TMP_DIR/suspicious.tmp"
write_section "Файлы с suid" "$TMP_DIR/suid.tmp"
write_section "Диски" "$TMP_DIR/disks.tmp"
write_section "Разделы" "$TMP_DIR/partitions.tmp"
write_section "Файловые системы" "$TMP_DIR/filesystems.tmp"
write_section "Точки монтирования" "$TMP_DIR/mountpoints.tmp"
write_section "LVM" "$TMP_DIR/lvm.tmp"
write_section "Docker" "$TMP_DIR/docker.tmp"
log_run
echo "Отчет создан: $REPORT"
