public class Pedidos
{
    private const string Columnas = "Id, Fecha";
    public string Uno() { return "SELECT * FROM Pedidos WHERE Id = @id"; }
    public string Dos() { return $"SELECT {Columnas} FROM Pedidos WHERE Id = @id"; }
    public string Tres(Consulta c, string id) { return $"SELECT * FROM Pedidos WHERE Id = {c.Param(id)}"; }
}