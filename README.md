# Постановка задачи

Настроить деплой приложения [polytech-masters-app](https://github.com/mariohuq/polytech-masters-app.git) в среде OpenStack, используя инструменты:

- Jenkins для запуска деплоя
- Ansible для оркестрации процесса развертывания приложения
- Terraform для управления виртуальными машинами
- Docker: приложение представляет собой набор docker-контейнеров, управляемых docker compose.

# Схема архитектуры и процесс развертывания

1. Пользователь нажимает **Build Now** в Jenkins.
2. Jenkins забирает IaaS-скрипты из этого репозитория, подставляет `Application Credentials` и запускает `ansible-playbook deploy.yaml`.
3. Ansible вызывает Terraform, который через API OpenStack создает инстанс `mhq-app-server`.
4. Ansible подключается к новому серверу по SSH ключом `hp`, ставит Docker, клонирует `polytech-masters-app` и запускает `docker compose`: сначала `db-init` создает `data.db`, затем стартует `api`, и после прохождения `healthcheck` поднимается `ui`.

```mermaid
flowchart TB
    User(["👤 Разработчик"])
    UserUser(["👤 Пользователь"])

    subgraph GitHub ["GitHub Repositories"]
        RepoInfra["📦 mariohuq/cc2026<br/>Jenkinsfile, deploy.yaml,<br/>.terraformrc, tf/*.tf"]
        RepoApp["📦 mariohuq/polytech-masters-app<br/>docker-compose.prod.yaml,<br/>Dockerfile.api, Dockerfile.ui,<br/>api/, src/, frontend/, init.sql"]
    end

    subgraph OpenStack ["☁️ OpenStack"]
        OS_API["🔑 OpenStack API (:5000)<br/>Keystone / Nova / Neutron<br/>(Auth: Application Credentials)"]

        subgraph SG_CICD ["🛡️ Security Group: ci-cd-sg-mhq<br/>Ingress: TCP 22, TCP 8080"]
            subgraph VM_CICD ["🖥️ VM: ci-cd-server-mhq (192.168.24.9)"]
                Jenkins["⚙️ Jenkins (:8080)<br/>Pipeline: mhq-deploy<br/>Creds: openstack-creds<br/>SSH Key: ~/.ssh/hp"]
                Ansible["📜 Ansible<br/>deploy.yaml"]
                Terraform["🏗️ Terraform"]

                Jenkins -->|"1. Запуск с TF_VAR_*"| Ansible
                Ansible -->|"2. Создание ВМ и SG"| Terraform
            end
        end

        subgraph SG_APP ["🛡️ Security Group: mhq-app-sg<br/>Ingress: TCP 22, TCP 80 (0.0.0.0/0)"]
            subgraph VM_APP ["🖥️ VM: mhq-app-server"]
                subgraph Docker ["🐳 Docker Engine + Docker Compose (prod)"]
                    UI["🌐 ui<br/>Nginx (Dockerfile.ui)<br/>Порт: 80:80"]
                    API["⚡ api<br/>Python / Uvicorn (Dockerfile.api)<br/>Внутр. порт: 8765<br/>Healthcheck: /health"]
                    DBInit["🛠️ db-init<br/>Alpine + sqlite3<br/>(выполняет init.sql и завершается)"]
                    DBVol[("💾 Host Volume<br/>./data/db_data/data.db<br/>(SQLite)")]

                    UI -->|"Proxy /api → http://api:8765<br/>(depends_on: healthy)"| API
                    API -->|"Чтение / Запись<br/>(depends_on: completed)"| DBVol
                    DBInit -->|"Инициализация схемы"| DBVol
                end
            end
        end
    end

    %% Внешние связи
    User -->|"HTTP :8080<br/>Нажатие Build Now"| Jenkins
    UserUser -->|"HTTP :80<br/>Открытие сайта"| UI

    Jenkins -->|"git pull"| RepoInfra
    Terraform -->|"HTTPS :5000<br/>Создает SG + VM"| OS_API
    Ansible -->|"3. SSH :22 (ключ hp)<br/>Ставит Docker, Git,<br/>запускает compose"| VM_APP
    VM_APP -->|"4. git clone"| RepoApp
```

# Развертывание среды CI/CD

## Создание CI/CD-сервера в OpenStack

Документация: https://docs.openstack.org/nova/2026.2/user/launch-instances.html

0. Подключитесь к сети с помощью VPN.

1. Откройте веб-интерфейс OpenStack (`https://cloud.crplab.ru`), перейдите в **Network → Security Groups** и создайте группу `ci-cd-sg-mhq` с входящими (**Ingress**) правилами:
   * **TCP порт 22** (SSH) — `0.0.0.0/0`
   * **TCP порт 8080** (веб-интерфейс Jenkins) — `0.0.0.0/0`
2. Перейдите в **Compute → Instances → Launch Instance**. Создайте ВМ:
   * **Instance Name:** `ci-cd-server-mhq`
   * **Source:** `ubuntu-26.04`
   * **Flavor:** `m1.small`
   * **Network:** `student-net`
   * **Security Groups:** `ci-cd-sg-mhq`
   * **Key Pair:** выберите или создайте SSH-ключ (в нашем примере `hp`)

## Установка Jenkins

1. Подключитесь к созданной ВМ по SSH

	```shell
	ssh -i ~/.ssh/hp ubuntu@192.168.24.9
	```

2. Установите Java и Jenkins

	Документация: https://www.jenkins.io/doc/book/installing/linux/#debianubuntu

	Java:

	```bash
	sudo apt update
	sudo apt install -y fontconfig openjdk-21-jre
	java -version
	```

	Jenkins:

	```bash
	sudo mkdir -p /etc/apt/keyrings
	sudo wget -O /etc/apt/keyrings/jenkins-keyring.asc \
	  https://pkg.jenkins.io/debian-stable/jenkins.io-2026.key

	echo "deb [signed-by=/etc/apt/keyrings/jenkins-keyring.asc]" \
	  https://pkg.jenkins.io/debian-stable binary/ | sudo tee \
	  /etc/apt/sources.list.d/jenkins.list > /dev/null

	sudo apt install -y jenkins
	sudo systemctl enable --now jenkins
	```

	Проверка:

	```shell
	sudo systemctl status jenkins
	```

	Jenkins доступен по адресу http://192.168.24.9:8080

3. Разблокируйте Jenkins, следуя инструкции в интерфейсе, затем смените пароль

4. Установите плагины Jenkins

	* Credentials
	* Pipeline
	* Git

## Установка Ansible и Terraform

1. Подключитесь к созданной ВМ по SSH

	```shell
	ssh -i ~/.ssh/hp ubuntu@192.168.24.9
	```

2. Установите Ansible

	```bash
	sudo apt install -y ansible
	```

3. Установите Terraform

	```bash
	sudo apt install -y git curl unzip
	curl -LO https://hashicorp-releases.yandexcloud.net/terraform/1.16.5/terraform_1.16.5_linux_amd64.zip
	unzip terraform_1.16.5_linux_amd64.zip
	sudo mv terraform /usr/local/bin/
	sudo chmod +x /usr/local/bin/terraform
	rm terraform_1.16.5_linux_amd64.zip LICENSE.*
	```

	Проверка:

	```shell
	ansible --version
	terraform --version
	```

## Настройка SSH-ключа для пользователя jenkins

Jenkins запускает Ansible от имени пользователя `jenkins`, поэтому ему нужен приватный SSH-ключ `jenkins-mhq`, чтобы подключаться к создаваемому серверу приложения:

```bash
sudo su - jenkins
mkdir .ssh
ssh-keygen -t ed25519 -f .ssh/jenkins-mhq -C jenkins-mhq
```

## Управление доступом к OpenStack из Ansible

1. Создайте Application Credentials в OpenStack

	1. В веб-интерфейсе OpenStack перейдите в **Identity → Application Credentials → Create Application Credential**.
	2. Укажите имя (например, `terraform-ci`) и нажмите **Create**.
	3. Сохраните выданные **ID** и **Secret**.

2. Добавьте сredentials OpenStack в Jenkins

	Откройте **Manage Jenkins → Credentials → System → Global credentials → Add Credentials**.

	* Kind: `Username with password`.
	* Username: вставьте **ID** вашего Application Credential.
	* Password: вставьте **Secret** вашего Application Credential.
	* ID: `openstack-creds`.

## Создание Jenkins job

1. На главной странице нажмите **New Item**.
2. Введите имя (например, `mhq-deploy`), выберите **Pipeline** и нажмите **OK**.
3. В разделе **Pipeline**:
     * Definition: `Pipeline script from SCM`
     * SCM: `Git`
     * Repository URL: `https://github.com/mariohuq/cc2026.git`
     * Branch Specifier: `*/main`
     * Script Path: `Jenkinsfile`

# Деплой приложения polytech-masters-app

1. Откройте созданную job `mhq-deploy` в Jenkins.
2. Нажмите **Build Now**.
3. В блоке **Build History** выберите запущенную сборку (например, `#1`), перейдите в **Console Output**.
4. Дождитесь строки `Finished: SUCCESS`.
5. Найдите в логе строку от задачи `Print Server IP`:
   ```text
   "msg": "App will be available at http://<IP_ПРИЛОЖЕНИЯ>"
   ```
6. Откройте `http://<IP_ПРИЛОЖЕНИЯ>` в браузере — загрузится веб-интерфейс приложения, готового к работе.

# Заключение

Спроектирован и построен пайплайн по развертыванию веб-приложения по нажатию кнопки в Jenkins.

Следующий логический шаг - настроить Github CI, чтобы замкнуть цикл разработка-развертывание: при коммите в обозначенную ветку происходил деплой приложения.