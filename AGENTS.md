# Rakazo: contrato permanente de desenvolvimento e operacao

Este arquivo consolida o pedido inicial do projeto e deve orientar qualquer
agente que trabalhe neste repositorio. Leia tambem os documentos em `ops/`
antes de alterar Git, infraestrutura, deploy, persistencia ou configuracao.
Para sincronizacao upstream, contribuicoes e conflitos, siga tambem a skill
versionada em `.agents/skills/rakazo-upstream-maintenance/SKILL.md`.

## Objetivo do fork

Manter um fork portavel, isolado, reproduzivel e facil de migrar do Rakazo. O
Servidor 37 e somente o ambiente inicial. A instalacao sera migrada para uma
VPS exclusiva da OVHcloud sem mudar o endpoint publico, o historico do produto
ou os segredos que protegem sessoes e credenciais.

O fork deve continuar preparado para futuras modificacoes proprias, incluindo
app nativo em Swift para iPhone, Apple Watch, Live Activities, Push
Notifications, integracoes, novos `AgentRuntime` e adaptacoes no sistema de
agentes. Nao implemente essas frentes antes de um pedido explicito.

## Git e GitHub

- O fork oficial deste produto e `https://github.com/victormorenos/rakazo`.
- `origin` deve apontar para `https://github.com/victormorenos/rakazo.git`.
- `upstream` deve apontar para `https://github.com/elie222/rakazo.git`.
- Antes de criar fork ou alterar qualquer remote, confirme o usuario GitHub
  autenticado. Nunca invente usuario, organizacao ou credencial.
- `main` acompanha `upstream/main` e deve permanecer livre de modificacoes
  proprias.
- Todo desenvolvimento e toda documentacao propria acontecem em `product` ou
  em branches derivadas de `product` que depois sejam integradas nela.
- Producao e homologacao usam exclusivamente `product`.
- Nunca desenvolva nem faca deploy diretamente de `main`.
- Conflitos com atualizacoes oficiais devem ser resolvidos em `product`, nunca
  transformando `main` numa branch divergente do upstream.
- Nao faca force-push, rebase destrutivo, reset destrutivo ou alteracao de
  historico sem autorizacao explicita.

Fluxo normal de atualizacao:

```bash
git fetch upstream

git checkout main
git merge --ff-only upstream/main
git push origin main

git checkout product
git merge main
git push origin product
```

Antes de publicar, confirme que `main`, `origin/main` e `upstream/main` ainda
representam a linha oficial e que as mudancas proprias estao em `product`.

## Principios para alteracoes

- Preserve a arquitetura oficial do Rakazo sempre que possivel.
- Prefira mudancas operacionais em `ops/` para reduzir conflitos com upstream.
- Evite mudancas funcionais grandes enquanto o pedido estiver restrito a Git,
  deploy, isolamento, persistencia, backup, restore ou migracao.
- Nao substitua imagens oficiais sem necessidade demonstrada.
- Nao atualize Node, npm, pnpm, Prisma ou outras dependencias apenas porque ha
  versoes mais novas. Respeite o lockfile e builds reproduziveis.
- Nao codifique IP, hostname ou dominio em codigo funcional. Valores publicos
  e internos devem vir do ambiente. Documentacao e templates operacionais
  podem registrar o endpoint permanente quando necessario.
- Nunca inclua secrets, tokens, chaves privadas, dumps, `.env` ou credenciais
  no Git, em imagens Docker, scripts ou logs de relatorio.
- Preserve alteracoes do usuario e nao reverta trabalho alheio sem instrucao.

## Endpoint permanente

O endpoint publico permanente e:

```text
https://steverakazo.professordoiphone.com.br
```

Ele permanece igual no Servidor 37 e depois da migracao para OVHcloud. No
cutover, altere somente o destino DNS na Cloudflare e a infraestrutura do novo
host. Mantenha alinhados:

```dotenv
BETTER_AUTH_URL=https://steverakazo.professordoiphone.com.br
WEB_ORIGIN=https://steverakazo.professordoiphone.com.br
API_URL=https://steverakazo.professordoiphone.com.br
WEB_ALLOWED_HOSTS=steverakazo.professordoiphone.com.br
```

Nao emita certificado para hostname inexistente. Quando o DNS estiver pronto,
use o vhost separado em `ops/nginx/rakazo.conf.example`, Certbot por webroot e
o hook versionado de reload do Nginx.

## Servidor 37

- Acesso SSH: `ssh -i ~/.ssh/server-37.27.142.237 root@37.27.142.237`.
- Raiz exclusiva: `/opt/rakazo`.
- Repositorio: `/opt/rakazo/repository`.
- Dados da aplicacao: `/opt/rakazo/data`.
- Dados do PostgreSQL: `/opt/rakazo/postgres`.
- Backups: `/opt/rakazo/backups`.
- Configuracao operacional: `/opt/rakazo/config`.
- Scripts auxiliares: `/opt/rakazo/scripts`.
- Nao crie dependencia de caminhos fora de `/opt/rakazo`, exceto integracoes
  padrao e explicitamente documentadas do host, como Nginx, Certbot e o socket
  Docker usado somente pelo supervisor.
- O Nginx existente e gerenciado pelo aaPanel em `/www/server/nginx`; nao use
  `systemctl restart nginx` por suposicao. Sempre execute `nginx -t` antes de
  um reload pelo binario correto.
- Nao altere, reinicie, remova ou reutilize recursos de outros projetos.

Antes de subir ou reconfigurar containers, liste e confira:

1. containers existentes;
2. redes Docker existentes;
3. volumes existentes;
4. portas em uso;
5. nomes e bindings que possam conflitar.

## Docker e isolamento

- Use o Docker Compose oficial adaptado somente quando necessario para
  isolamento, seguranca e portabilidade.
- Use explicitamente o Compose project name `rakazo`.
- Nao instale PostgreSQL para o Rakazo diretamente no host.
- Nao use PostgreSQL ou MariaDB de outros projetos ou do host.
- Use o PostgreSQL 16 containerizado e dados exclusivos do Rakazo.
- Nao misture redes, volumes, bind mounts ou nomes de containers com outros
  projetos.
- Nao use `network_mode: host`.
- Nao publique PostgreSQL, Sandbox Supervisor, Docker socket ou computadores
  dos bots na internet.
- API, Web e PostgreSQL devem permanecer em loopback quando houver reverse
  proxy; supervisor fica somente nas redes privadas do Compose.
- O Docker socket deve ser montado apenas no supervisor oficial que cria os
  computadores dos bots. API e worker nao recebem o socket.
- Cada bot deve usar seu proprio computador/container na rede privada do
  projeto, conforme a arquitetura oficial.
- Nunca use `SANDBOX_PROVIDER=desktop` no servidor.
- Nao execute `docker system prune -a`, `docker volume prune`,
  `docker compose down -v` ou equivalentes em deploy normal.
- Um deploy nunca apaga volumes ou dados persistentes.

Bindings atuais no Servidor 37:

```text
Web         127.0.0.1:5173
API         127.0.0.1:13100 -> container:3100
PostgreSQL  127.0.0.1:5433  -> container:5432
Supervisor  somente rede Docker privada
```

Se uma porta do host estiver ocupada, altere somente o binding externo por
variavel de ambiente, preservando portas e comunicacao internas do Compose.

## Runtime de agentes e modelos

- Mantenha `AGENT_RUNTIME=pi`.
- Mantenha `SANDBOX_PROVIDER=docker`.
- Nao remova o runtime Pi nem substitua o sistema de modelos sem pedido.
- Preserve o onboarding OpenAI Codex pela conta ChatGPT Plus ou Pro.
- `OPENROUTER_API_KEY` pode permanecer vazio se o onboarding continuar
  funcional.
- A conexao do modelo e feita posteriormente pela interface; nao invente API
  keys nem configure servico pago sem autorizacao.

## Ambiente e segredos

- Crie `.env` a partir de `.env.example` ou por `ops/bootstrap.sh`.
- `.env` nunca entra no Git e deve ter permissao restrita.
- Gere valores aleatorios fortes para `BETTER_AUTH_SECRET`, `ENCRYPTION_KEY`,
  senha do PostgreSQL e token do supervisor.
- Nunca use placeholders de desenvolvimento em ambiente implantado.
- Preserve `BETTER_AUTH_SECRET` e `ENCRYPTION_KEY` durante redeploy, restore e
  migracao. A perda ou troca desses valores pode invalidar sessoes e tornar
  credenciais criptografadas irrecuperaveis.
- Preserve tambem senha do PostgreSQL, token do supervisor e todas as demais
  credenciais que forem adicionadas.
- `ops/env.backup.example` e `/opt/rakazo/config/env.backup.example` contem
  apenas nomes de variaveis, nunca valores reais.
- Nao passe secrets como argumentos de linha de comando quando houver forma
  segura por arquivo, ambiente protegido ou secret store.

## Persistencia

Devem sobreviver a `docker compose down`, redeploy, upgrade e migracao:

- banco PostgreSQL;
- `DATA_DIR`;
- homes dos bots;
- artefatos;
- push tokens e configuracoes persistentes;
- credenciais criptografadas;
- secrets e configuracao do ambiente.

PostgreSQL fica fora do `DATA_DIR`, em `/opt/rakazo/postgres`, para que API,
worker e supervisor nao enxerguem os arquivos brutos do banco.

Depois de mudancas relevantes, valide persistencia com um ciclo nao destrutivo
de Compose. Nunca teste restore sobrescrevendo dados reais. Use um projeto
Compose, portas, redes e diretorios temporarios completamente isolados.

## Deploy e saude

Comando oficial:

```bash
cd /opt/rakazo/repository
./ops/deploy.sh
```

O deploy deve:

1. exigir a branch `product` e arvore Git limpa;
2. atualizar por fast-forward, sem reescrever historico;
3. usar explicitamente o `.env` e o project name `rakazo`;
4. construir com lockfile congelado;
5. executar migracoes;
6. subir o Compose sem remover volumes;
7. aguardar e validar PostgreSQL, Supervisor, API, Worker e Web;
8. consultar o endpoint de health da API;
9. exibir o estado final dos containers.

Um deploy so esta concluido quando os cinco servicos essenciais estao
saudaveis, a API responde e a interface publica abre por HTTPS. Confirme que o
onboarding carrega, mas nao crie conta nem credencial em nome do usuario.

## Reverse proxy, TLS e Cloudflare

- A interface publica passa somente por Nginx HTTP/HTTPS.
- Use um vhost exclusivo para `steverakazo.professordoiphone.com.br`.
- Nao modifique vhosts existentes sem necessidade.
- Redirecione HTTP para HTTPS, mantendo a rota HTTP-01 do Certbot.
- Valide certificado, cadeia, hostname, redirect, HSTS e WebSockets.
- Mantenha o timer do Certbot e instale `ops/certbot-deploy-hook.sh` em
  `/etc/letsencrypt/renewal-hooks/deploy/rakazo-nginx-reload`.
- Teste renovacao com `certbot renew --dry-run --no-random-sleep-on-renew`.
- Na migracao, recrie o certificado no novo host e depois altere o registro DNS
  da Cloudflare para a OVHcloud. O hostname da aplicacao nao muda.

## Backup e restore

Backup oficial:

```bash
cd /opt/rakazo/repository
./ops/backup.sh nome-do-backup
```

Cada backup deve conter pelo menos:

```text
rakazo.sql
homes.tgz
```

Restore oficial:

```bash
cd /opt/rakazo/repository
./ops/restore.sh /opt/rakazo/backups/nome-do-backup --confirm
```

- `--allow-existing` so pode ser usado deliberadamente num destino nao vazio.
- Pare apenas containers de bots identificados por labels do projeto Rakazo.
- Nunca pare containers alheios por busca generica de nome.
- Antes do restore, valide a existencia e legibilidade dos artefatos.
- Tenha timeout para PostgreSQL e confirme que o processo final esta pronto.
- Valide SQL e tar antes de considerar o backup utilizavel.
- Restore destrutivo deve ser testado em ambiente separado, nunca sobre dados
  reais apenas para cumprir checklist.

## Migracao para OVHcloud

A migracao esperada e:

```text
Servidor 37
  -> backup PostgreSQL
  -> backup DATA_DIR/homes
  -> copia segura do .env e secrets
  -> clone de product na nova VPS
  -> Docker e Compose
  -> restore PostgreSQL e DATA_DIR
  -> deploy e healthchecks
  -> certificado no novo host
  -> troca do destino DNS na Cloudflare
  -> validacao final
```

Nao dependa do IP, hostname, banco, rede, volume ou servico de outro projeto do
Servidor 37. Mantenha a raiz `/opt/rakazo` no destino para simplificar. Antes
do cutover, teste a nova VPS de forma isolada; so depois aponte o DNS. Preserve
o backup final do servidor antigo ate concluir a janela de seguranca.

## CI/CD e acoes externas

- Deploy automatizado, se criado, ocorre somente a partir de `product`.
- Nunca faca deploy automatico de `main`.
- Execute build/test antes do deploy.
- Chaves privadas nunca entram no repositorio.
- Use GitHub Secrets e documente apenas os nomes necessarios.
- Commit, push, publicacao, DNS, certificado e deploy devem ter um unico
  responsavel por vez e ocorrer em sequencia.
- Nao configure integracao externa ou servico pago sem credenciais e escopo
  fornecidos pelo usuario.

## Checklist antes de encerrar mudancas operacionais

1. `product` publicada e checkout remoto no commit esperado;
2. `main` ainda limpa e alinhada a `upstream/main`;
3. remotes `origin` e `upstream` corretos;
4. cinco servicos essenciais saudaveis;
5. interface HTTPS e API respondendo;
6. PostgreSQL e `DATA_DIR` persistentes;
7. PostgreSQL, supervisor e socket Docker nao publicos;
8. backup criado e validado quando pertinente;
9. restore validado isoladamente quando pertinente;
10. documentacao em `ops/` atualizada;
11. nenhum secret ou `.env` versionado;
12. nenhuma alteracao involuntaria em outros projetos do host.

Documentacao operacional principal:

- `ops/DEPLOYMENT.md`
- `ops/SERVER-37.md`
- `ops/UPDATE-UPSTREAM.md`
- `ops/MIGRATION.md`

## Diretrizes publicas do repositorio

- This is a public repository: assume all tracked content and diffs are public. Never commit secrets, `.env` files, private URLs, personal/customer data, or real production data; use fake placeholders. Review `git status` and the staged diff before committing, and never force-add ignored files. If private data appears, stop and alert the maintainer.
- Rakazo targets web, Electron desktop, and Expo mobile; Electron hosts the web UI. Consider every surface when changing features or contracts.
- Prefer shared packages for domain logic, contracts, API behavior, and reusable UI. Keep genuinely native navigation, storage, permissions, and interactions platform-specific.
- Treat auth, secret handling, sandbox boundaries, host commands, and integrations as security-sensitive. Keep tests deterministic and offline by default.
