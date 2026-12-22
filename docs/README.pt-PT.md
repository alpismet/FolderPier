![FolderPier distribui as pastas de um projeto por vários discos](Overview.png)

[English](../README.md) · [Türkçe](README.tr.md) · **Português**

# Um projeto, vários discos

Mantenha as notas no Mac e guarde os vídeos num SSD externo. A pré-visualização 1.2 cria pastas reais no projeto. Para ver o conteúdo no Finder, é necessário o macOS 26 ou posterior e a extensão de sistema de ficheiros FolderPier ativa.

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

Em **Nova ligação** (⌘N), escolha a direção.

- **Mostrar uma pasta aqui** mantém os ficheiros no SSD. Escolha primeiro a pasta no disco e depois a pasta do projeto onde a quer ver.
- **Mover e guardar aqui** copia uma pasta do projeto para o disco. Confirme os caminhos, o tamanho e a contagem. Os dois volumes devem ser APFS graváveis. Guardar o original continua a ocupar espaço no Mac.

Verifique a extensão em Definições do Sistema → Geral → Itens de início de sessão e extensões → Por categoria → Extensões do sistema de ficheiros. Mesmo com a extensão ativa, é necessário um perfil FSKit. Verifique com `folderpier finder-status`. [Compilação com perfil](../CONTRIBUTING.md#build-with-an-fskit-profile) Enquanto a pasta estiver desligada, ficará vazia no Finder. Abra **Ficheiros** para consultar a lista e abrir a origem. Guarde um catálogo para pesquisar offline. Desligue a pasta antes de ejetar o disco.

**Remover do projeto** permite enviar o atalho antigo para o Lixo ou esquecer apenas o registo. Os originais ficam no disco. Se a transferência for interrompida, reveja o caminho e escolha **Mover cópia incompleta para o Lixo**. O FolderPier verifica a cópia e o original antes de continuar.

## Pastas expansíveis no Finder

Em alternativa, escolha **Adicionar pasta a partir de uma imagem**. Use uma imagem APFS `.sparseimage` sua, desmontada e com um único volume, por pasta. Escolha um nome disponível no projeto. Selecione **Ligar** para trabalhar na pasta com o emblema verde. Os ficheiros são gravados no disco que contém a imagem.

No menu **…** da pasta, ative a etiqueta do disco de origem. No Finder, clique com o botão secundário no cabeçalho da lista e ative **Etiquetas**. Só a pasta principal recebe a etiqueta. O Finder continua a reconhecer o volume e pode manter uma entrada antiga na barra lateral.

Antes de ejetar o disco físico, feche os ficheiros e selecione **Desligar** no FolderPier. Expanda a pasta esbatida para consultar os últimos nomes guardados. Faça duplo clique numa referência para ver o tamanho original e o disco necessário. O Finder pode mostrar o tamanho da referência e a extensão `.folderpieritem`. Volte a ligar o disco e selecione **Ligar**. [Limites e exemplo](GUIDE.md#expandable-folders-in-finder)

## Utilizar com um assistente de IA

Um assistente com acesso à linha de comandos do Mac pode consultar `folderpier help` para descobrir as operações em JSON. Peça-lhe, por exemplo, que procure “entrevista” nos catálogos disponíveis e indique a data de cada captura sem alterar os ficheiros. As alterações têm uma pré-visualização. As transferências exigem ainda o identificador do plano. A extensão do Finder é opcional e o macOS controla a apresentação dos emblemas.

[Comandos e IA](AUTOMATION.md) · [Recuperação](GUIDE.md#recover-a-transfer) · [Finder](GUIDE.md#finder-badges) · [Versões](https://github.com/alpismet/FolderPier/releases)
