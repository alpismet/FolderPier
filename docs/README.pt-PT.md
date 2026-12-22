![FolderPier distribui as pastas de um projeto por vários discos](Overview.png)

[English](../README.md) · [Türkçe](README.tr.md) · **Português**

# Um projeto, vários discos

Mantenha as notas no Mac e guarde os vídeos e as exportações num SSD externo. Abra a pasta do projeto como habitualmente. Os ficheiros que guardar nas pastas ligadas vão diretamente para o SSD. Ao desligar o disco, o FolderPier apresenta as pastas indisponíveis com um ícone esbatido e conserva as ligações.

## Instalar no Mac

Precisa do macOS 14 ou posterior e das ferramentas de desenvolvimento da Apple com Swift 6. O código é gratuito e está disponível sob a [licença MIT](../LICENSE). Esta versão é compilada localmente. O instalador com reconhecimento notarial da Apple ainda não está disponível.

```sh
git clone --branch codex/finder-image-folders https://github.com/alpismet/FolderPier.git
cd FolderPier
Scripts/build-app.sh
open .build/FolderPier.app
```

Copie `.build/FolderPier.app` para a pasta Aplicações para manter a aplicação no Mac.

## Escolher a operação

- **Associar pasta** (⌘N) cria uma ligação para uma pasta que já existe no disco. Selecione primeiro a pasta no SSD, depois a pasta do projeto e escolha um nome disponível.
- **Mover para disco** (⇧⌘M) copia uma pasta do Mac para um disco APFS gravável. Feche os ficheiros e confirme que tem uma cópia de segurança independente. Após a verificação, a pasta do projeto passa a ser uma ligação. Anote a localização da cópia original antes de concluir. **Manter ambas** continua a ocupar espaço no Mac.
- **Trazer de volta** substitui a ligação por uma cópia local e conserva a pasta no disco externo.
- **Catálogo offline** permite guardar nomes, tamanhos e datas enquanto o disco está ligado. Pode pesquisar a lista sem o SSD. Para abrir os ficheiros, volte a ligar o disco.
- **Associar conteúdo** (⇧⌘L) cria uma ligação por elemento visível. Os novos ficheiros criados diretamente no destino ficam nessa pasta. Mantenha a aplicação aberta para atualizar as ligações automaticamente.

> [!IMPORTANT]
> Apagar um ficheiro através de uma ligação apaga o original. **Esquecer ligação** remove o registo e o catálogo da aplicação, mantendo a ligação no disco. Dê nomes distintos aos discos. O Finder pode seguir o mesmo caminho para outro disco. A transferência requer APFS gravável nos dois volumes.

## Pastas expansíveis no Finder

Na pré-visualização 1.1, escolha **Adicionar pasta a partir de uma imagem**. Use uma imagem APFS `.sparseimage` sua, desmontada e com um único volume, por pasta. Escolha um nome disponível no projeto. Selecione **Ligar** para trabalhar na pasta com o emblema verde. Os ficheiros são gravados no disco que contém a imagem.

No menu **…** da pasta, ative a etiqueta do disco de origem. No Finder, clique com o botão secundário no cabeçalho da lista e ative **Etiquetas**. Só a pasta principal recebe a etiqueta. O Finder continua a reconhecer o volume e pode manter uma entrada antiga na barra lateral.

Antes de ejetar o disco físico, feche os ficheiros e selecione **Desligar** no FolderPier. Expanda a pasta esbatida para consultar os últimos nomes guardados. Faça duplo clique numa referência para ver o tamanho original e o disco necessário. O Finder pode mostrar o tamanho da referência e a extensão `.folderpieritem`. Volte a ligar o disco e selecione **Ligar**. [Limites e exemplo](GUIDE.md#expandable-folders-in-finder)

## Utilizar com um assistente de IA

Um assistente com acesso à linha de comandos do Mac pode consultar `folderpier help` para descobrir as operações em JSON. Peça-lhe, por exemplo, que procure “entrevista” nos catálogos disponíveis e indique a data de cada captura sem alterar os ficheiros. As alterações têm uma pré-visualização. As transferências exigem ainda o identificador do plano. A extensão do Finder é opcional e o macOS controla a apresentação dos emblemas.

[Comandos e IA](AUTOMATION.md) · [Recuperação](GUIDE.md#recover-a-transfer) · [Finder](GUIDE.md#finder-badges) · [Versões](https://github.com/alpismet/FolderPier/releases)
