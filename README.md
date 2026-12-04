# cpee-transformation

## Dependencies

The Ruby dependencies (riddl, xml-smart, ...) are installed with the gem. The
BPMN2 target additionally needs
[cpee-layout](https://github.com/etm/cpee-layout) (Node.js >= 22.22), which is
not a gem dependency. By default it is run through `npx`, which fetches it on
first use (so the first BPMN2 request needs network access and is slow). To
avoid that, install it and point `trans.conf` to it (see BPMN2 target):

```sh
npm install -g cpee-layout
```

Without Node.js, everything except the `/bpmn2/...` routes works.

## Service

`cpee-trans new DIR` scaffolds the service into `DIR`: the server `trans` and
its config `trans.conf`, which is read from the same directory.

`trans` (port 9295) transforms process models. Routes are
`/TARGET/SOURCE`, POSTed with the model as `description` and `type` set to
`description` (the transformed model), `dataelements` or `endpoints` (lists of
name/value pairs, from BPMN2 sources only).

| Route                       | Source   | Target                     |
| --------------------------- | -------- | -------------------------- |
| `/cpee/bpmn2`               | BPMN2    | CPEE                       |
| `/cpee/mermaid`             | mermaid  | CPEE                       |
| `/cpee/graphviz`            | graphviz | CPEE                       |
| `/bpmn2/cpee`               | CPEE     | BPMN2                      |
| `/bpmn2/mermaid`            | mermaid  | BPMN2                      |
| `/bpmn2/graphviz`           | graphviz | BPMN2                      |
| `/mermaid/cpee`             | CPEE     | mermaid                    |
| `/graphviz/cpee`            | CPEE     | graphviz                   |
| `/pnml/cpee`                | CPEE     | PNML                       |
| `/pnml-with-lifecycle/cpee` | CPEE     | PNML, calling/receiving/done |
| `/text-bf/cpee`             | CPEE     | text, text-bf              |
| `/text-df-PO-extended/cpee` | CPEE     | text, text-df-PO-extended  |
| `/text-df-PO-reduced/cpee`  | CPEE     | text, text-df-PO-reduced   |

```sh
curl -F 'description=@model.xml;type=text/xml' -F 'type=description' http://localhost:9295/bpmn2/cpee
```

### BPMN2 target

The BPMN2 target generates the CPEE model and lays it out with `cpee-bpmnexport`
from [cpee-layout](https://github.com/etm/cpee-layout) 2, so the result is BPMN
with diagram interchange, laid out as drawn by cpee-layout. How `cpee-bpmnexport` is
run is set in `trans.conf`. The default (also without a setting) is

```yaml
:bpmnexport: npx -y -p cpee-layout@^2.0.0 cpee-bpmnexport
```

and after `npm install -g cpee-layout` it can be

```yaml
:bpmnexport: cpee-bpmnexport
```

A command name is searched in `PATH`, a path (containing `/`) is relative to
the directory of `trans`, `~` works too, e.g.
`~/Projects/cpee-layout/bin/cpee-bpmnexport` for a checkout. Arguments may follow.

The layout direction follows the theme: selecting a theme sets the attribute
`theme_direction` (`lr` or `td`) of the instance, and the engine sends it as
`dir` on the `<description>` root. `-lr` is added for `lr`. For a testset,
`theme_direction` is read from its attributes. Putting `-lr` into `trans.conf`
makes every BPMN left to right.

`tools/trans_cpee-to-bpmn2 FNAME` does the same on the command line, using the
`server/trans.conf` of the gem. If `cpee-bpmnexport` can't be run or fails, the request returns 500.
