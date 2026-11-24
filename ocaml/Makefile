TOPFILE = Top
OCAMLC = ocamlfind c
OCAMLOPT = ocamlfind opt
OCAMLDEP = ocamlfind dep
SOURCES = Word32.ml Word32_tests.ml SM_ocanren.ml 
RUN_SOURCES = Bytecode_parser.ml RunBytecode.ml
TEST_MAIN = Top.ml
CAMLP5 = -syntax camlp5o -package GT.syntax,GT.syntax.all,OCanren.syntax 
PXFLAGS = $(CAMLP5)
BFLAGS = -rectypes -g -package GT,OCanren 
OFLAGS = $(BFLAGS) -inline 10

all:.depend $(TOPFILE)

RunBytecode: Word32.cmx Word32_tests.cmx SM_ocanren.cmx Bytecode_parser.cmx RunBytecode.cmx
	$(OCAMLOPT) -o $@ $(OFLAGS) -linkpkg $^

.depend: $(SOURCES) $(RUN_SOURCES) $(TEST_MAIN)
	$(OCAMLDEP) $(PXFLAGS) *.ml > .depend

$(TOPFILE): $(SOURCES:.ml=.cmx) $(TEST_MAIN:.ml=.cmx)
	$(OCAMLOPT) -o $(TOPFILE) $(OFLAGS) $(LIBS:.cma=.cmxa) -linkpkg $^

$(TOPFILE).byte: $(SOURCES:.ml=.cmo) $(TEST_MAIN:.ml=.cmo)
	$(OCAMLC) -o $(TOPFILE).byte $(BFLAGS) $(LIBS) -linkpkg $^

clean:
	rm -Rf *.cmi *.cmo *.cmx *.annot *.o *.opt *.byte *~ .depend RunBytecode Top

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

