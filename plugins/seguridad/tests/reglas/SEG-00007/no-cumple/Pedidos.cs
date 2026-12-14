public class Pedidos
{
    public string Uno(string id) { return "SELECT * FROM Pedidos WHERE Id = " + id; }
    public string Dos(string nombre) { return $"SELECT * FROM Clientes WHERE Nombre = '{nombre}'"; }
    public string Tres(string id) { return string.Format("DELETE FROM Pedidos WHERE Id = {0}", id); }
}