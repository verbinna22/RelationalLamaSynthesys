TOPFILE = Top
OCAMLC = ocamlfind c
OCAMLOPT = ocamlfind opt
OCAMLDEP = ocamlfind dep
SOURCES = Word32.ml Word32_tests.ml ProtoStd.ml SM_ocanren.ml
RUN_SOURCES = Bytecode_parser.ml RunBytecode.ml PairedExecution.ml PairedSnapshot.ml RunPaired.ml PairedDump.ml SynthesizeX86.ml RunSynthesizeX86.ml
PAIRED_TEST_SOURCES = PairedExecution_tests.ml PairedExecution_test_main.ml
STATE_TEXT_SOURCES = State_text.ml
TEST_MAIN = Top.ml
X86_SOURCES = X86_ocanren.ml StateEquivalence.ml X86_tests.ml StateEquivalence_tests.ml X86_top.ml
ASSEMBLY_SOURCES = Assembly_parser.ml RunAssembly.ml
ABSTRACT_SOURCES = Word32_abstract.ml SM_ocanren_abstract.ml X86_ocanren_abstract.ml StateEquivalence_abstract.ml State_text_abstract.ml State_text_variables_abstract.ml PairedDump_abstract.ml PairedSM_abstract.ml PairedExecution_abstract.ml SynthesizeX86_abstract.ml
CAMLP5 = -syntax camlp5o -package GT.syntax,GT.syntax.all,OCanren.syntax 
PXFLAGS = $(CAMLP5)
BFLAGS = -rectypes -g -package GT,OCanren,sexplib
OFLAGS = $(BFLAGS) -inline 10

all:.depend $(TOPFILE) StateText

.PHONY: StateText
StateText: State_text.cmx

RunBytecode: Word32.cmx Word32_tests.cmx ProtoStd.cmx SM_ocanren.cmx Bytecode_parser.cmx RunBytecode.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

X86: Word32.cmx Word32_tests.cmx ProtoStd.cmx SM_ocanren.cmx $(X86_SOURCES:.ml=.cmx)
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

RunAssembly: Word32.cmx ProtoStd.cmx X86_ocanren.cmx Assembly_parser.cmx RunAssembly.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

RunPaired: Word32.cmx Word32_tests.cmx ProtoStd.cmx SM_ocanren.cmx X86_ocanren.cmx StateEquivalence.cmx Bytecode_parser.cmx Assembly_parser.cmx PairedExecution.cmx State_text.cmx PairedSnapshot.cmx RunPaired.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

RunSynthesizeX86: Word32.cmx Word32_tests.cmx ProtoStd.cmx SM_ocanren.cmx X86_ocanren.cmx StateEquivalence.cmx Bytecode_parser.cmx Assembly_parser.cmx PairedExecution.cmx State_text.cmx PairedDump.cmx SynthesizeX86.cmx RunSynthesizeX86.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

RunSynthesizeX86_abstract: Word32.cmx ProtoStd.cmx $(ABSTRACT_SOURCES:.ml=.cmx) RunSynthesizeX86_abstract.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

RunAbstractGeneration: Word32.cmx ProtoStd.cmx $(ABSTRACT_SOURCES:.ml=.cmx) AbstractGeneration.cmx RunAbstractGeneration.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -package unix -linkpkg $^

AbstractTests: Word32.cmx ProtoStd.cmx $(ABSTRACT_SOURCES:.ml=.cmx) Abstract_tests.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

PairedSMAbstractTests: Word32.cmx ProtoStd.cmx $(ABSTRACT_SOURCES:.ml=.cmx) State_text_variables_abstract_tests.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

AbstractGenerationTests: Word32.cmx ProtoStd.cmx $(ABSTRACT_SOURCES:.ml=.cmx) AbstractGeneration.cmx AbstractGeneration_tests.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

PairedExecutionTests: Word32.cmx Word32_tests.cmx ProtoStd.cmx SM_ocanren.cmx X86_ocanren.cmx StateEquivalence.cmx Bytecode_parser.cmx Assembly_parser.cmx PairedExecution.cmx $(PAIRED_TEST_SOURCES:.ml=.cmx)
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

.depend: Makefile $(ABSTRACT_SOURCES) AbstractGeneration.ml RunAbstractGeneration.ml RunSynthesizeX86_abstract.ml $(wildcard Abstract_tests.ml AbstractGeneration_tests.ml State_text_variables_abstract_tests.ml) $(SOURCES) $(RUN_SOURCES) $(TEST_MAIN) $(X86_SOURCES) $(ASSEMBLY_SOURCES) $(PAIRED_TEST_SOURCES) $(STATE_TEXT_SOURCES)
	$(OCAMLDEP) $(PXFLAGS) *.ml > .depend

$(TOPFILE): $(SOURCES:.ml=.cmx) $(TEST_MAIN:.ml=.cmx)
	$(OCAMLOPT) -o $(TOPFILE) $(OFLAGS) $(LIBS:.cma=.cmxa) -linkpkg $^

$(TOPFILE).byte: $(SOURCES:.ml=.cmo) $(TEST_MAIN:.ml=.cmo)
	$(OCAMLC) -o $(TOPFILE).byte $(BFLAGS) $(LIBS) -linkpkg $^

clean:
	rm -Rf *.cmi *.cmo *.cmx *.annot *.o *.opt *.byte *~ .depend RunBytecode Top X86 RunAssembly RunPaired RunSynthesizeX86 RunSynthesizeX86_abstract RunAbstractGeneration AbstractTests PairedSMAbstractTests AbstractGenerationTests PairedExecutionTests

-include .depend
# generic rules

###############
%.cmi: %.mli
	$(OCAMLC) -c $(BFLAGS) $(PXFLAGS) $<

# Note: cmi <- mli should go first
%.cmi: %.ml
	$(OCAMLC) -c $(BFLAGS) $(PXFLAGS) $<

%.cmo: %.ml
	$(OCAMLC) -c $(BFLAGS) $(PXFLAGS) $<

%.o: %.ml
	$(OCAMLOPT) -c $(OFLAGS) $(STATIC) $(PXFLAGS) $<

%.cmx: %.ml
	$(OCAMLOPT) -c $(OFLAGS) $(STATIC) $(PXFLAGS) $<

