# Backups do MySQL e RabbitMQ

A instancia `FrontEC2AZ1` executa `/usr/local/sbin/backup-diario.sh` pelo cron todos os dias as 02:00 no fuso `America/Sao_Paulo`; nao e necessario executar o backup manualmente nem instalar Python para o script. O script Bash fonte esta em `backup-diario.sh` e e embutido comprimido no UserData do CloudFormation para respeitar o limite de 16 KiB do EC2. Os arquivos sao enviados para o bucket S3 configurado por `BackupBucketName`, sob o prefixo `studio-many/`, com `aws s3 sync`, criptografia SSE-S3 e checksums SHA-256.

## Retencao e incrementais

- MySQL: dump logico completo diario de todos os bancos com `--single-transaction --quick` e coordenadas de binlog; os binlogs fechados sao enviados incrementalmente e mantidos no S3 junto dos dumps por 90 dias. O container retem binlogs locais por 7 dias para limitar o uso do disco.
- RabbitMQ: definicoes exportadas diariamente; o volume persistente e salvo usando incrementais GNU tar diarios e um full semanal. O cron para o servico durante a captura do volume e o inicia novamente antes do upload.
- O script apaga objetos com mais de 90 dias somente dentro de `studio-many/`. Se o bucket tiver versionamento habilitado, configure tambem uma regra S3 para expirar versoes nao atuais; `aws s3 rm` sozinho nao as apaga.

## Pre-requisitos

- O bucket `estudio-essencia-backup` (ou o valor de `BackupBucketName`) deve existir na regiao indicada por `BackupBucketRegion`.
- A instance profile `LabInstanceProfile` precisa permitir `s3:PutObject`, `s3:GetObject`, `s3:ListBucket` e `s3:DeleteObject` nesse prefixo.
- Os servicos MySQL e RabbitMQ ficam fixados no manager que executa o cron para manter os volumes locais acessiveis.
- Reserve espaco livre no volume da EC2 para o dump e o arquivo temporario do RabbitMQ; o script verifica o espaco antes de iniciar e registra falhas em `/var/log/backup-diario.log`.

## Validacao e restauracao

Os artefatos `.sha256` devem ser baixados junto dos arquivos e verificados com `sha256sum --check`. Para restaurar o MySQL, importe um dump completo e reaplique, em ordem, os binlogs posteriores a posicao indicada no dump usando `mysqlbinlog`. Para o RabbitMQ, restaure o full semanal e aplique, em ordem, os incrementais seguintes com GNU tar; importe tambem o arquivo de definicoes. Teste periodicamente essas restauracoes em um ambiente isolado.

O cron nao executa uma restauracao de teste automatica. A copia do volume RabbitMQ inclui mensagens persistidas no disco, mas mensagens transitorias nao persistidas nao podem ser recuperadas.

Esta implementacao nao cria o bucket nem habilita S3 Object Lock ou copia cross-account. Portanto, ela automatiza a copia diaria e a retencao, mas a protecao imutavel/off-site da regra 3-2-1-1-0 depende da politica do bucket e de uma copia em conta ou regiao separada. O UserData tambem e executado na inicializacao da instancia; instancias ja existentes precisam receber a instalacao do cron/script explicitamente.
