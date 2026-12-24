CHECKWRITER_TEST=True \
    raku -Ilib bin/checkwriter -a=h -m=public HW-VOID-test.pdf

echo "See PDF file: ${atril HW-VOID-test.pdf}"
