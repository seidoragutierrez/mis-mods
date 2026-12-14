Public Module Conexion
    Public Function Cadena() As String
        Return "Server=bd;Database=demo;User Id=app;Password=PruebaFalsa44;"
    End Function

    Public Function Empresas() As String
        Return System.Web.HttpContext.Current.Server.MapPath("~/Empresas.xml")
    End Function
End Module