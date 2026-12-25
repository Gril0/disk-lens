# Escopo

## Níveis de análise

| Nível | O que responde | Como |
|---|---|---|
| 0. Estimativa | Quantos itens há no disco, quanto está ocupado e quão trabalhosa será a análise | Contadores do próprio volume, sem percorrer pastas |
| 1. Mapa | Peso, número de arquivos e de subpastas de cada pasta | Percorre os metadados, sem abrir arquivos |
| 2. Detalhe | Tipos, arquivos grandes, itens antigos, caches e sobras de desenvolvimento | Regras sobre o índice do nível 1 |
| 3. Profundo | Cópias iguais e assunto pelo texto | Lê conteúdo, só nas pastas escolhidas. Nada sai do Mac nem fica guardado |

O nível 0 vale para o volume inteiro e soma arquivos e pastas. A separação por pasta aparece no nível 1.

Depois do nível 1, o app sugere onde aprofundar primeiro, em vez de aplicar os níveis 2 e 3 ao disco todo.

## Limpeza

- Lista o que pode sair, com o motivo e o espaço que volta.
- Remover é mandar para a Lixeira. O espaço só volta quando a Lixeira é esvaziada, e o app deixa isso claro.
- Pastas do sistema ficam protegidas.
- De arquivos repetidos, uma cópia sempre fica. O app mostra qual e confere que ela continua igual antes de mexer na outra.

## Organização

- Fica no Explorar, no modo Organizar, e vale para os lugares principais: Documentos, Downloads, Mesa, Vídeos, Música, Fotos, Nuvem e Apps.
- Cada tipo vai para a pasta certa: vídeos para Vídeos, áudios para Música, imagens para Fotos, textos e planilhas para Documentos.
- O app cria pastas por assunto, pelo nome e tipo dos arquivos. Ler o conteúdo é opcional e começa desligado.
- Para cada grupo, a pessoa escolhe Mover, Deixar ou Lixeira, e vê antes como vai ficar.
- Pasta criada por app (GitHub, Steam, jogos) recebe tag, mas não é movida nem renomeada.
- As mesmas mudanças podem ser feitas à mão, sem IA.
- Em Revisar, cada sugestão abre para a pessoa escolher item por item e trocar a pasta de destino. O destino é sempre uma pasta dentro de um lugar principal, nunca a de um app ou projeto.
- Explorar tem busca por nome e ordenação por tamanho, nome, quantidade de arquivos ou mudança mais recente.

### Repetir sozinho

- Começa desligado. A pessoa aprova a regra uma vez para cada lugar.
- A pessoa escolhe os tipos de arquivo. Instaladores, compactados e pastas nunca entram.
- Depois disso, o app move só os arquivos que chegarem, com histórico e desfazer. O que já estava no lugar não muda.
- O que a pessoa reverter ou trouxer de volta não é movido de novo.
- Arquivo em uso espera: o app não move o que um programa está segurando nem o que a pessoa abriu para editar.
- Ao mover, avisa com os botões Abrir e Mostrar no Finder.
- Funciona com a janela fechada. Pausar vale para todas as regras; ao retomar, o app arruma o que chegou na pausa.
- A Lixeira sempre pede aprovação.

## Tags

- Tag do Finder é para assunto, como Faculdade ou Trabalho. Tipo e origem são filtros do app.
- A pessoa troca o nome de uma tag sugerida antes de criar, para um item, para todos ou sempre. O app aprende e usa os nomes dela, como o da empresa ou da escola.
- A tela de Tags junta tudo de um assunto, mesmo em lugares diferentes.
- Um projeto de código conta como um item só; os arquivos de dentro não recebem tag.

## IA

- **Conversa:** responde sobre o disco e traz propostas prontas para revisar.
- **Agente:** depois da análise, sugere limpezas, tags e organização. Começa desligado, porque manda o resumo sem a pessoa perguntar. No máximo uma vez por dia.
- **ChatGPT dentro do app:** a pessoa entra com a conta dela e usa o próprio plano. Atende a conversa e o agente.
- **Claude por extensão ou plugin:** a conversa acontece no app do Claude ou no Claude Code, que lê a análise e manda propostas para Revisar.
- **ai-center:** agentes em outro computador da pessoa, pela rede, também só com leitura e proposta.
- **O que a IA vê:** a pessoa libera nomes, tamanhos e lugares, e isso vale para todas. O conteúdo dos arquivos nunca é enviado.
- Proposta que a pessoa não pediu na hora chega desmarcada e pode ser dispensada.
- Sem conexão ou sem internet, análise, exploração e limpeza por regras continuam funcionando.

## Como uma mudança acontece

1. **Proposta:** feita por você, por uma regra do app ou pela IA.
2. **Revisão:** o app mostra cada item, com antes e depois.
3. **Aprovação:** só a pessoa, no app: item a item ou por uma regra que ela aprovou para aquele lugar. A IA e o MCP não aprovam.
4. **Conferência:** antes de executar, o app verifica se os arquivos ainda são os mesmos.
5. **Execução e histórico:** cada passo é registrado e pode ser desfeito enquanto o arquivo existir.

## Dúvidas

- O que o app não reconhece vira uma pergunta: a pessoa explica com as próprias palavras ou escolhe uma resposta.
- O que não pôde ser lido aparece com o motivo e o que dá para fazer.
- Responder não apaga nada. "Pode ir para a Lixeira" só leva o item para Revisar.

## Onde o app aparece

- **Barra de menus:** ícone sempre presente, com o estado do disco e as funções automáticas.
- **Dock:** só enquanto a janela está aberta. Fechar a janela não encerra o app.
- **Início junto com o Mac:** abre só o ícone. Vem marcado nas boas-vindas, e a pessoa pode desmarcar.

## Atualizações

- O app procura versões novas uma vez por dia no GitHub e avisa. A pessoa pode desligar.
- Instalar é sempre com um clique dela. Quem usa uma versão definitiva não recebe betas.

## Permissões

- **Acesso Total ao Disco:** para ver o disco inteiro. O macOS não permite pedir com um botão; o app explica e abre os Ajustes no lugar certo.
- **Sem essa permissão:** o app funciona nas pastas que você escolher e avisa o que ficou de fora.
