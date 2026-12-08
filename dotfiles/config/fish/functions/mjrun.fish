function mjrun --description 'Ejecuta una clase principal de Java vía Maven'
    if test (count $argv) -eq 0
        echo "Error: Se requiere el nombre cualificado de la clase principal."
        echo "Uso correcto: mjrun com.paquete.Clase"
        return 1
    end
    mvn exec:java -Dexec.mainClass="$argv[1]"
end
