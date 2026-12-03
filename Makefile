SHELL := /bin/bash

VENV=.venv
REQUIREMENTS_SERVER=server/requirements.txt
LOCAL_LIBS=../lensql_sqlerrors ../lensql_sqlscope ../lensql_sqlchecker ../lensql_sqlexercise

COMPOSE_PROJECT_NAME=$(subst .,,$(notdir $(patsubst %/,%,$(CURDIR))))
PORT=3001

ifeq ($(OS),Windows_NT)
	VENV_BIN=$(VENV)/Scripts
else
	VENV_BIN=$(VENV)/bin
endif

.PHONY: $(VENV)_upgrade dev prod stop stop_app stop_user_dbs setup psql active_users dump clean locales_extract locales_compile recategorize_errors stress_start stress_stop maintenance maintenance_stop logs install_local_libs recategorize_goals test bash

prod: stop_app locales_compile test
	export PORT=$(PORT) && docker compose --profile prod up -d --build
	@tput cnorm

dev: stop_prod locales_compile test
	export PORT=$(PORT) && docker compose --profile dev up --build --watch
	@tput cnorm

logs:
	docker compose --profile dev --profile prod --profile maintenance logs -f
	@tput cnorm

stop: stop_prod stop_dev stop_user_dbs

stop_prod:
	docker compose --profile prod --profile maintenance down
	@tput cnorm

stop_dev:
	docker compose --profile dev --profile maintenance down
	@tput cnorm

stop_user_dbs:
	docker rm -f $$(docker ps -aq --filter "label=${COMPOSE_PROJECT_NAME}_db_user") || true
	@tput cnorm

maintenance:
	export PORT=$(PORT) && docker compose down nginx_prod nginx_dev
	export PORT=$(PORT) && docker compose up -d nginx_maintenance
	@tput cnorm

maintenance_stop:
	 export PORT=$(PORT) && docker compose down nginx_maintenance
	@tput cnorm

test: $(VENV)
	$(VENV_BIN)/python -m pytest tests $(PYTEST_ARGS)

.PHONY: test_dependencies

test_dependencies: $(VENV)
	$(VENV_BIN)/python scripts/test_all.py $(PYTEST_ARGS)

setup:
	docker exec $(COMPOSE_PROJECT_NAME)_server python /app/server/setup/setup.py

recategorize_errors:
	docker exec $(COMPOSE_PROJECT_NAME)_server python /app/server/scripts/recategorize_errors.py $(RECATEGORIZE_ARGS)

recategorize_goals:
	docker exec $(COMPOSE_PROJECT_NAME)_server python /app/server/scripts/recategorize_goals.py $(RECATEGORIZE_ARGS)

.PHONY: recategorize_complexity
recategorize_complexity:
	docker exec $(COMPOSE_PROJECT_NAME)_server python /app/server/scripts/recategorize_complexity.py $(RECATEGORIZE_ARGS)


bash:
	docker exec -it $(COMPOSE_PROJECT_NAME)_server bash

psql:
	docker exec -it $(COMPOSE_PROJECT_NAME)_db_admin psql -U postgres

active_users:
	docker exec -t $(COMPOSE_PROJECT_NAME)_db_admin psql -U postgres -c "SELECT * FROM lensql.v_active_users;"

dump:
	docker exec -t $(COMPOSE_PROJECT_NAME)_db_admin pg_dump -U postgres -n lensql > dump_admin_$(shell date +'%Y.%m.%d-%H.%M.%S').sql

locales_extract: $(VENV)
	$(VENV_BIN)/pybabel extract -F server/babel.cfg -o server/messages.pot server/
	$(VENV_BIN)/pybabel update -i server/messages.pot -d server/locales
	rm -r server/messages.pot

locales_compile: $(VENV)
	$(VENV_BIN)/pybabel compile -d server/locales

$(VENV):
	python -m venv $(VENV)
	$(VENV_BIN)/python -m pip install --upgrade -r $(REQUIREMENTS_SERVER)

$(VENV)_upgrade: $(VENV)
	$(VENV_BIN)/python -m pip install --upgrade -r $(REQUIREMENTS_SERVER)

clean:
	find . -type d -name '__pycache__' -print0 | xargs -0 rm -r || true
	rm -f server/messages.pot
	find server/locales -name '*.mo' -delete

install_local_libs: $(VENV)
	rm -f server/requirements/{sqlerrors,sqlscope,sqlchecker,sqlexercise}-*.whl
	$(VENV_BIN)/python -m pip wheel --no-deps --wheel-dir server/requirements $(LOCAL_LIBS)

	$(VENV_BIN)/python -m pip install --force-reinstall --no-deps server/requirements/*.whl

stress_start:
	for i in `seq 1 $(STRESS_COUNT)`; do docker run --rm -d --env MYSQL_RANDOM_ROOT_PASSWORD=true --name "test_mysql_$$i" mysql --innodb-use-native-aio=0; done
	for i in `seq 1 $(STRESS_COUNT)`; do docker run --rm -d --env POSTGRES_PASSWORD=password --name "test_postgres_$$i" postgres; done

stress_stop:
	for i in `seq 1 $(STRESS_COUNT)`; do docker stop "test_postgres_$$i"; done || true
	for i in `seq 1 $(STRESS_COUNT)`; do docker stop "test_mysql_$$i"; done || true
