<div align="center">

**Университет ИТМО**

# Практическая работа № 5

**Основы контейнеризации в Linux. Docker**

Дисциплина: «Введение в Linux»

Выполнил: Жеребор Станислав Сергеевич  
Группа: 1.2  
Преподаватель: Береснев Артём Дмитриевич

Санкт-Петербург, 2026

</div>

## Цель работы

Изучить создание и запуск контейнеров Docker, сборку образов, способы хранения данных и взаимодействие контейнеров по сети. Развернуть WordPress с базой данных MySQL и проверить сохранность записи после пересоздания контейнеров. Дополнить скрипт инвентаризации из практической работы № 4.

## Используемый стенд

| Параметр | Значение |
|---|---|
| Среда виртуализации | Oracle VirtualBox |
| Гостевая ОС | Debian GNU/Linux 13.7 (trixie), `debian-vm` |
| Доступ к ВМ | SSH, `127.0.0.1:2221` → порт 22 |
| Доступ к сайту | `127.0.0.1:8080` → порт 8080 ВМ |
| Docker Engine | 29.10.2 |
| Дата выполнения | 16 декабря 2026 г. |

Для выполнения команд использовались сценарии Bash с правами root. Команды и их вывод сохранялись с помощью `set -x` и `tee` в каталоге `artifacts/`. Ниже приведены основные команды из журналов.

## Часть 1. Установка и проверка Docker

До установки Docker выполнен первый запуск скрипта инвентаризации. Затем в APT добавлены ключ и официальный репозиторий Docker для Debian trixie. При первой попытке установки сервер вернул HTTP 404 для пакета `patch`. Установка повторена без рекомендуемых пакетов.

~~~bash
apt-get update
apt-get install -y --no-install-recommends docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
systemctl enable --now docker
systemctl status docker --no-pager
docker run hello-world
docker version
docker system info
~~~

При запуске `hello-world` клиент обратился к демону Docker. Образ на ВМ отсутствовал, поэтому демон загрузил его из Docker Hub, создал контейнер и запустил программу. После вывода `Hello from Docker!` программа завершилась.

Версии клиента и сервера совпали (29.10.2). Драйвер хранения — `overlayfs`. После проверки на ВМ остались один образ и один остановленный контейнер.

**Артефакты**

- [01_install.txt](artifacts/01_install.txt) — установка, проверка службы, вывод тестового контейнера и сведения о Docker.

## Часть 2. Создание контейнеров и управление ими

### Состояния контейнеров

~~~bash
docker pull nginx
docker pull ubuntu
docker images
docker create --name web1 nginx
docker ps
docker ps -a
docker start web1
docker ps
docker stop web1
~~~

После `create` контейнер `web1` отображался только в общем списке со статусом `Created`. После запуска он появился в `docker ps`, после остановки остался в `docker ps -a` со статусом `Exited`.

~~~bash
docker run -d --name web2 nginx
docker run -it --name u1 ubuntu bash -c 'echo "Ubuntu"; exit'
docker run --rm ubuntu echo 'Hello, Docker!'
docker run -d --name web3 --memory=256m --cpus=0.5 nginx
~~~

Контейнеры nginx работали в фоне. Для `u1` использовались открытый стандартный ввод и псевдотерминал. Команды оболочке переданы через `bash -c`. После выхода из Bash контейнер остановился. Одноразовый контейнер с параметром `--rm` после выполнения команды удалился автоматически.

### Процессы и ограничения ресурсов

~~~bash
docker logs web2
docker top web2
ps -ef | grep '[n]ginx'
pid=$(docker inspect -f '{{.State.Pid}}' web2)
grep NSpid /proc/"$pid"/status
pstree -sp "$pid"
docker exec web2 ls /
docker exec -it web2 bash -c 'pwd; whoami'
docker stats --no-stream
docker inspect web3 | grep -E '"(IPAddress|Memory|NanoCpus)"'
~~~

В выводе `docker top` и `ps` PID главного процесса nginx в `web2` совпал. В пространстве имён контейнера этот же процесс имел PID 1.

~~~text
NSpid: 10997 1
systemd(1)---containerd-shim(10973)---nginx(10997)---nginx(11045)
~~~

Для `web3` получены IP-адрес `172.17.0.3`, `Memory = 268435456` байт (256 МиБ) и `NanoCpus = 500000000` (0,5 CPU).

### Проверка подтверждения удаления

После проверки имени ВМ и списка контейнеров учебные контейнеры удалены по именам, завершённый `hello-world` — по фильтру. Для проверки однострочной команды созданы `test1` и `test2`.

~~~bash
IFS= read -r -p 'I AM SURE? ' reply && [[ "$reply" == 'I AM SURE' ]] && { docker ps -aq | xargs -r docker rm -f; } || echo CANCELED
~~~

`IFS=` сохраняет пробелы по краям строки, а `read -r` отключает обработку обратной косой черты. Параметр `-q` оставляет в выводе только идентификаторы. При пустом списке `xargs -r` пропускает запуск команды удаления.

| Ввод | Результат |
|---|---|
| `NO` | Выведено `CANCELED`, оба контейнера остались |
| `I AM SURE` | Оба контейнера удалены |
| `I AM SURE` при пустом списке | Команда завершилась без ошибки |

**Артефакты**

- [02-05.txt](artifacts/02-05.txt) — состояния контейнеров, процессы, статистика, параметры `web3` и три проверки удаления.

## Часть 3. Создание образов через commit и Dockerfile

### Установка nano в контейнере

~~~bash
docker run -dit --name base ubuntu
docker exec base bash -c 'apt-get update && apt-get install -y nano'
docker diff base
docker run --rm ubuntu which nano
docker commit base my_ubuntu_nano
docker run --rm my_ubuntu_nano which nano
docker rm -f base
docker run --rm my_ubuntu_nano which nano
~~~

В списке изменений появилась строка `A /usr/bin/nano`. В новом контейнере из исходного образа `which nano` завершилась с кодом 1. В образе `my_ubuntu_nano` команда вывела `/usr/bin/nano` как до удаления `base`, так и после него.

### Сборка образа

В отдельном каталоге создан файл `Dockerfile`.

~~~dockerfile
FROM ubuntu:24.04
RUN apt-get update && apt-get install -y nano iputils-ping && rm -rf /var/lib/apt/lists/*
CMD ["/bin/bash"]
~~~

~~~bash
docker build -t my-ubuntu:1.0 .
docker run --rm my-ubuntu:1.0 bash -c 'nano --version && ping -c 1 localhost'
docker images
docker image history my_ubuntu_nano
docker image history my-ubuntu:1.0
~~~

| Образ | Размер на диске | Результат просмотра истории |
|---|---:|---|
| `my_ubuntu_nano:latest` | 240 МБ | Верхний слой 47,8 МБ с командой `/bin/bash` |
| `my-ubuntu:1.0` | 121 МБ | Видны `RUN` с установкой пакетов и `CMD` для запуска Bash |

Разница составила 119 МБ. При сборке по Dockerfile индексы APT удалялись в той же инструкции, в которой устанавливались пакеты. На размер также повлияли разные базовые образы (`ubuntu:latest` и `ubuntu:24.04`) и состав пакетов.

**Артефакты**

- [03_diff.txt](artifacts/03_diff.txt) — полный список изменений контейнера.
- [Dockerfile](artifacts/Dockerfile) — описание сборки.
- [02-05.txt](artifacts/02-05.txt) — первые 20 строк `docker diff`, проверки программ, размеры и история образов.

## Часть 4. Хранение данных и сеть

### Монтирование каталога и копирование файлов

~~~bash
mkdir /tmp/realdir
echo host >/tmp/realdir/host.txt
docker run -d --name d1 -v /tmp/realdir:/app ubuntu sleep infinity
docker exec d1 ls /app
docker exec d1 bash -c 'echo container >/app/guest.txt'
cat /tmp/realdir/guest.txt
docker cp /tmp/realdir/host.txt d1:/tmp/copy
docker cp d1:/tmp/copy artifacts/04_copy.txt
cmp /tmp/realdir/host.txt artifacts/04_copy.txt
~~~

В контейнере был виден файл `host.txt`, созданный на ВМ. На ВМ из файла `guest.txt` прочитана строка `container`. При копировании через `docker cp` в обе стороны команда `cmp` различий не обнаружила.

### Именованный том

~~~bash
docker volume create my_data
docker run -d --name d2 -v my_data:/data ubuntu sleep infinity
docker exec d2 bash -c 'echo saved >/data/test'
docker rm -f d2
docker run --rm -v my_data:/data ubuntu cat /data/test
docker volume inspect my_data
~~~

Новый контейнер прочитал строку `saved`. Путь к данным тома на ВМ — `/var/lib/docker/volumes/my_data/_data`.

### Публикация порта и взаимодействие по имени

~~~bash
docker run -d --name web -p 8080:80 nginx
curl http://localhost:8080
ss -ltnp | grep 8080
docker stop web
docker rm web
docker network create my_network
for n in u1 u2; do docker run -dit --name "$n" --network my_network my-ubuntu:1.0; done
docker exec u1 ping -c 2 u2
docker network ls
docker network inspect my_network
~~~

Через порт 8080 получена страница nginx. После удаления `web` порт освободился для WordPress. В сети `my_network` контейнер `u1` обратился к `u2` по имени. На два запроса получены два ответа, потерь нет. По окончании проверки учебные контейнеры, том и сеть удалены.

**Артефакты**

- [04_copy.txt](artifacts/04_copy.txt) — копия тестового файла.
- [02-05.txt](artifacts/02-05.txt) — результаты проверок монтирования, тома, порта и сети.


## Часть 5. Развёртывание WordPress и MySQL

### Блок А. Передача параметров через командную строку

~~~bash
docker pull mysql:8.0
docker pull wordpress:6.8-php8.3-apache
docker network create wp_net
mkdir -p /wp/db_data /wp/wp_data
docker run -d --name wp_db --network wp_net -v /wp/db_data:/var/lib/mysql -e MYSQL_ROOT_PASSWORD=DemoRoot05 -e MYSQL_DATABASE=wordpress -e MYSQL_USER=wp -e MYSQL_PASSWORD=DemoWP05 mysql:8.0
docker run -d --name wp_web --network wp_net -v /wp/wp_data:/var/www/html/wp-content -p 8080:80 -e WORDPRESS_DB_HOST=wp_db -e WORDPRESS_DB_NAME=wordpress -e WORDPRESS_DB_USER=wp -e WORDPRESS_DB_PASSWORD=DemoWP05 wordpress:6.8-php8.3-apache
docker ps
docker stats --no-stream
curl -I http://localhost:8080
~~~

| Параметр | Назначение |
|---|---|
| `-d` | Запуск в фоновом режиме |
| `--name` | Имя контейнера |
| `--network wp_net` | Подключение к общей пользовательской сети |
| `-v` | Монтирование каталога ВМ по указанному пути в контейнере |
| `-p 8080:80` | Перенаправление запросов с порта 8080 ВМ на порт 80 веб-сервера |
| `-e` | Передача отдельной переменной окружения |

В контейнере `wp_db` заданы пароль администратора MySQL, имя базы и данные пользователя приложения. В `wp_web` адресом сервера БД указано имя `wp_db`. Для подключения использовались база `wordpress` и пользователь `wp`. В командах и протоколах приведены учебные пароли.

При первом запуске WordPress возвращал HTTP 500, пока MySQL выполнял инициализацию. После её завершения на основном компьютере открылась страница установки. После настройки сайта создана запись № 5 «Проверка сохранности данных в Docker». С ВМ получен ответ `HTTP/1.1 200 OK`.

### Блок Б. Пересоздание контейнеров

Перед удалением контейнеров проверены точки монтирования и сохранён результат запроса к таблице `wp_posts`. Для передачи параметров подготовлены два файла.

**db.env**

~~~text
MYSQL_ROOT_PASSWORD=DemoRoot05
MYSQL_DATABASE=wordpress
MYSQL_USER=wp
MYSQL_PASSWORD=DemoWP05
~~~

**wp.env**

~~~text
WORDPRESS_DB_HOST=wp_db
WORDPRESS_DB_NAME=wordpress
WORDPRESS_DB_USER=wp
WORDPRESS_DB_PASSWORD=DemoWP05
~~~

~~~bash
chmod 600 db.env wp.env
ls -l db.env wp.env
docker stop wp_web wp_db
docker rm wp_web wp_db
docker run -d --name wp_db --network wp_net -v /wp/db_data:/var/lib/mysql --env-file db.env --memory=512m --cpus=0.5 mysql:8.0
docker run -d --name wp_web --network wp_net -v /wp/wp_data:/var/www/html/wp-content -p 8080:80 --env-file wp.env --memory=512m --cpus=0.5 wordpress:6.8-php8.3-apache
docker inspect -f '{{.Name}} {{.HostConfig.Memory}} {{.HostConfig.NanoCpus}}' wp_db wp_web
~~~

`--env-file` задаёт файл переменных окружения. Для обоих файлов получены права `-rw-------`, владелец `root`. Параметры `--memory=512m` и `--cpus=0.5` ограничивают каждый контейнер 512 МиБ памяти и половиной процессорного времени одного ядра.

| Контейнер | ID до удаления | ID после создания | Memory, байт | NanoCpus |
|---|---|---|---:|---:|
| `wp_db` | `7e616a8738f2` | `02f240755eba` | 536870912 | 500000000 |
| `wp_web` | `b9a445c6d3d4` | `409ee835556b` | 536870912 | 500000000 |

Идентификаторы обоих контейнеров изменились. При повторном подключении каталогов `/wp/db_data` и `/wp/wp_data` запись открылась по прежнему адресу `http://127.0.0.1:8080/?p=5`. В обеих выгрузках MySQL сохранился ID 5. Кириллица в выводе клиента отображалась вопросительными знаками, поэтому заголовок дополнительно проверен по HTML страницы.

Второй снимок ВМ сделан после завершения работы. Состояние перед удалением контейнеров отдельным снимком не зафиксировано.

**Артефакты**

- [02-05.txt](artifacts/02-05.txt) — первый запуск MySQL и WordPress.
- [05_http.txt](artifacts/05_http.txt), [05_windows.txt](artifacts/05_windows.txt) — ответ сайта с ВМ и заголовок записи при проверке из Windows.
- [05B-06.txt](artifacts/05B-06.txt) — содержимое и права файлов окружения, команды пересоздания и проверка ограничений.
- [posts_before.txt](artifacts/posts_before.txt), [posts_after.txt](artifacts/posts_after.txt), [05_title.txt](artifacts/05_title.txt) — результаты запроса до и после пересоздания и заголовок страницы после проверки.

## Часть 6. Описание Docker в скрипте инвентаризации

### Реализация

На основе `script_passport_v4.sh` создана версия `script_passport_v5.sh`. Функция `collect_docker` проверяет наличие клиента и состояние службы. Проверка Docker выполняется отдельно от обязательных зависимостей, поэтому скрипт может собрать сведения о системе до установки Docker.

Для получения данных используются команды с указанием формата вывода.

~~~bash
docker version --format 'Клиент {{.Client.Version}}, сервер {{.Server.Version}}'
docker images --format '{{.Repository}}\t{{.Tag}}\t{{.ID}}\t{{.Size}}'
docker ps --format '{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
~~~

Если список работающих контейнеров пуст, выводится «Запущенных контейнеров нет». Результат сбора сохраняется во временном файле `docker.tmp`. Функция `write_section` добавляет раздел в отчёт, `log_run` записывает версию v5, дату и путь к отчёту. При выходе временный каталог удаляется функцией `cleanup`.

### Тестирование

| Состояние | Результат |
|---|---|
| До установки | «Docker не установлен». Выполнение завершилось с кодом 0 |
| Служба запущена | Клиент и сервер 29.10.2, семь образов, два контейнера `wp_db` и `wp_web` |
| После `systemctl stop docker docker.socket` | «Docker установлен, служба не запущена» |

После проверки служба и оба контейнера запущены повторно. В итоговом выводе `docker ps` оба контейнера имели статус `Up`, сайт вернул HTTP 200.

**Артефакты**

- [script_passport_v5.sh](artifacts/script_passport_v5.sh) — исходный код.
- [06_before.txt](artifacts/06_before.txt), [06_running.txt](artifacts/06_running.txt), [06_stopped.txt](artifacts/06_stopped.txt) — отчёты для трёх состояний.
- [06_log.txt](artifacts/06_log.txt) — журнал запусков.

## Ответы на контрольные вопросы

### 1. Чем контейнер отличается от виртуальной машины?

ВМ запускает собственное ядро на виртуальном оборудовании. Контейнер использует ядро хоста. Пространства имён изолируют процессы, сеть и точки монтирования, cgroups учитывают и ограничивают ресурсы.

### 2. Чем образ отличается от контейнера? Почему nano не появился в исходном образе?

Образ состоит из слоёв только для чтения. Контейнер получает собственный слой для записи. При удалении контейнера этот слой исчезает, поэтому установка nano в base не меняет исходный образ. Именованные тома и каталоги хоста сохраняются.

### 3. Что показывают docker diff и docker commit?

docker diff отмечает добавление буквой A, изменение C и удаление D. docker commit сохраняет изменения записываемого слоя в новом образе. Содержимое подключённых томов и состояние оперативной памяти туда не входят.

### 4. В чём недостатки commit по сравнению с Dockerfile?

При commit трудно повторить сборку, проверить последовательность команд и исключить случайные файлы, кеши и секреты. Он подходит для временного сохранения эксперимента перед отладкой.

### 5. Был ли MySQL доступен из внешней сети?

В заданной конфигурации MySQL доступен для wp_web по имени wp_db в wp_net. Порт 3306 на ВМ не публикуется, поэтому через проброс VirtualBox снаружи к нему подключиться нельзя.

### 6. Почему запись сохранилась после пересоздания контейнеров?

В /wp/db_data остаётся база с записями и настройками. В /wp/wp_data остаются файлы wp-content. Повторное монтирование и одинаковые параметры БД позволяют восстановить сайт.

### 7. Как настроить автоматический запуск контейнеров без Docker Compose?

Включить службу через systemctl enable docker и задать политику перезапуска, например docker update --restart unless-stopped wp_db wp_web.

### 8. Как выбрать версию образа и чем неудобен тег latest?

Команда docker pull ubuntu:24.04 выбирает тег релиза. latest может измениться без изменения команды. Для точного воспроизведения содержимого образа используют digest.

### 9. Как посмотреть команду запуска процесса и её аргументы?

Команда ps -ww -p PID -o args= выводит аргументы запуска. PID основного процесса контейнера на хосте показывает docker inspect -f '{{.State.Pid}}' web2. Остальные процессы видны в docker top web2.

### 10. В чём преимущество --env-file перед передачей параметров через -e?

Файл параметров проще использовать повторно. Значения не попадают в историю команд запуска. Режим 600 оставляет чтение и запись владельцу. Пользователь с доступом к Docker всё ещё может увидеть окружение контейнера.

### 11. Чем опасно массовое удаление контейнеров и что произойдёт с bind mount?

Массовое удаление принудительно завершает даже работающие контейнеры и уничтожает их записываемые слои. Точная фраза подтверждения снижает риск случайного запуска. Данные bind mount остаются на хосте.

### 12. Как скрипт определяет состояние Docker?

[Скрипт v5](artifacts/script_passport_v5.sh) проверяет command -v docker и systemctl is-active --quiet docker. Если служба остановлена, он выводит «Docker установлен, служба не запущена» и пропускает запросы к демону.

## Вывод

В ходе работы установлен Docker Engine, проверены запуск и остановка контейнеров, публикация порта и взаимодействие по имени. Установка редактора в контейнере не изменила исходный образ Ubuntu. После сохранения изменений через `commit` редактор остался доступен и после удаления исходного контейнера.

После пересоздания WordPress и MySQL идентификаторы контейнеров изменились, а запись № 5 сохранилась благодаря размещению базы данных в каталоге ВМ. Скрипт инвентаризации v5 сформировал отчёты до установки Docker, при работающей и при остановленной службе.
