function jrun --description 'Ejecuta una clase Java compilada desde target/classes'
    if test (count $argv) -eq 0
        echo "Error: Proporciona el nombre de la clase."
        echo "Uso: jrun <paquete.ClasePrincipal> [argumentos...]"
        return 1
    end
    
    java -cp target/classes $argv
end
